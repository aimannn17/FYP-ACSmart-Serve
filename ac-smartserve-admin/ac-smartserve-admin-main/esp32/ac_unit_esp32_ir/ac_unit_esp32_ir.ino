/*
  AC SmartServe - ESP32 controls the REAL air conditioner by infrared (IR),
  the same way the AC's own remote does.

  App (tablet) -> Firestore "airConditioners" -> ESP32 -> IR LED -> AC

  Wiring
    DHT11 module      + -> 3V3,  - -> GND,  S -> D4 (GPIO 4)   (room temperature)
    IR transmitter    KY-005 module: S -> D13 (GPIO 13), + -> 3V3 (or VIN), - -> GND
                      Point the IR LED at the AC's front panel, 1-2 m away.
    OLED 0.96"        GND -> GND, VCC -> 3V3, SCL -> D22, SDA -> D21  (optional)
    Blue LED (GPIO 2) blinks each time an IR command is sent.

  Set AC_BRAND below to your AC's brand protocol name, for example
    DAIKIN, PANASONIC_AC, MITSUBISHI_AC, SAMSUNG_AC, LG, MIDEA, GREE,
    SHARP_AC, TOSHIBA_AC, HITACHI_AC, HAIER_AC, FUJITSU_AC, CARRIER_AC64, TCL112AC
  If you are not sure, use an IR receiver and the IRremoteESP8266 example
  "IRrecvDumpV2": press the AC remote at it and it prints "Protocol : ...".

  Libraries: "DHT sensor library" (Adafruit), "ArduinoJson" (Benoit Blanchon),
             "Adafruit SSD1306" (+ "Adafruit GFX Library"),
             "IRremoteESP8266" (David Conran / crankyoldgit) version 2.9.0 or newer
  Board: "ESP32 Dev Module"
*/
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <DHT.h>
#include <time.h>
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <IRremoteESP8266.h>
#include <IRac.h>
#include <IRutils.h>

// ---- fill these in ----------------------------------------------------------
// Wi-Fi, Firebase and device login: kept in secrets.h (not on GitHub).
#include "secrets.h"
const char* AC_DOC_ID = "DaNghpnQGQ1AOkSZNS1W";   // airConditioners/<this id>
const char* AC_BRAND  = "MIDEA";    // your AC brand protocol (see the list at the top)
const int   AC_MODEL  = 1;          // some brands have several models; try 1 first

// Smart cooling: if the room is still warmer than the user's target, the ESP32
// lowers the AC's own setting 1 C at a time (never more than BOOST_MAX_DROP below
// the target), then raises it back once the room reaches the target.
// The user's target in the app never changes.
const bool          SMART_COOLING  = true;
const float         BOOST_MARGIN   = 1.0;                 // C above target before boosting
const int           BOOST_MAX_DROP = 4;                   // lowest = target - 4 C
const int           AC_MIN_TEMP    = 16;                  // the AC's own minimum
const unsigned long BOOST_EVERY_MS = 2UL * 60UL * 1000UL; // check every 2 minutes
// -----------------------------------------------------------------------------

#define DHT_PIN   4
#define DHT_TYPE  DHT11      // change to DHT22 if you use that sensor
#define LED_PIN   2
#define LED2_PIN  26
#define IR_PIN    13

DHT dht(DHT_PIN, DHT_TYPE);
Adafruit_SSD1306 oled(128, 64, &Wire, -1);
bool oledOk = false;
IRac irAc(IR_PIN);
decode_type_t acProtocol = decode_type_t::UNKNOWN;

String roomText(float room) {
  if (isnan(room)) return String("--");
  String t = String(room, 1);
  t += " C";
  return t;
}

// Shows up to 4 lines on the OLED (does nothing if no OLED is wired).
void showScreen(const String& l1, const String& l2, const String& l3, const String& l4) {
  if (!oledOk) return;
  oled.clearDisplay();
  oled.setTextColor(SSD1306_WHITE);
  oled.setTextSize(1);
  oled.setCursor(0, 0);
  oled.println("AC SmartServe");
  oled.drawLine(0, 10, 127, 10, SSD1306_WHITE);
  oled.setCursor(0, 14);
  oled.setTextSize(2);
  oled.println(l1);              // big line: room temperature
  oled.setTextSize(1);
  oled.setCursor(0, 34);
  oled.println(l2);
  oled.setCursor(0, 44);
  oled.println(l3);
  oled.setCursor(0, 54);
  oled.println(l4);
  oled.display();
}
String idToken;
unsigned long tokenExpiresAt = 0;

// Last confirmed state of the AC (what the app shows as the AC's real state)
bool   acPower   = false;
int    acSetTemp = 24;
String acFan     = "Auto";
String acMode    = "Cool";
int    irTemp    = -1;            // temperature actually sent to the AC (smart cooling)
unsigned long lastBoostCheck = 0;

String docUrl() {
  return String("https://firestore.googleapis.com/v1/projects/") + PROJECT +
         "/databases/(default)/documents/airConditioners/" + AC_DOC_ID;
}

int request(const char* method, const String& url, const String& body, String& out, bool auth) {
  WiFiClientSecure client;
  client.setInsecure();                 // fine for a demo; skips certificate checks
  HTTPClient http;
  http.begin(client, url);
  http.addHeader("Content-Type", "application/json");
  if (auth) http.addHeader("Authorization", "Bearer " + idToken);
  int code = http.sendRequest(method, body);
  out = http.getString();
  http.end();
  return code;
}

bool signIn() {
  String url = String("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=") + API_KEY;
  String body = String("{\"email\":\"") + EMAIL + "\",\"password\":\"" + PASSWORD + "\",\"returnSecureToken\":true}";
  String resp;
  int code = request("POST", url, body, resp, false);
  if (code != 200) {
    Serial.printf("Sign-in failed (%d): %s\n", code, resp.c_str());
    showScreen("--", "Firebase login", "FAILED", "check EMAIL/PASSWORD");
    return false;
  }
  JsonDocument doc;
  deserializeJson(doc, resp);
  idToken = doc["idToken"].as<String>();
  tokenExpiresAt = millis() + 50UL * 60UL * 1000UL;   // tokens last 1 h; refresh at 50 min
  Serial.println("Signed in to Firebase");
  Serial.print("Device UID (put this in Firestore users/<UID>): ");
  Serial.println(doc["localId"].as<String>());
  return true;
}

String isoNow() {
  time_t now = time(nullptr);
  struct tm t;
  gmtime_r(&now, &t);
  char buf[30];
  strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%SZ", &t);
  return String(buf);
}

// Firestore numbers can come back as integerValue (text) or doubleValue.
double numField(JsonVariant f, double fallback) {
  if (!f["integerValue"].isNull()) return String(f["integerValue"].as<const char*>()).toDouble();
  if (!f["doubleValue"].isNull())  return f["doubleValue"].as<double>();
  return fallback;
}

String textField(JsonVariant f, const String& fallback) {
  if (!f["stringValue"].isNull()) {
    String s = f["stringValue"].as<String>();
    if (s.length() > 0) return s;
  }
  return fallback;
}

// Sends only the listed fields (the security rules allow the device to
// change nothing else).
int patchFields(JsonDocument& fields, const char* const keys[], int n) {
  String url = docUrl() + "?";
  for (int i = 0; i < n; i++) {
    if (i) url += "&";
    url += "updateMask.fieldPaths=";
    url += keys[i];
  }
  JsonDocument body;
  body["fields"] = fields.as<JsonObject>();
  String json, resp;
  serializeJson(body, json);
  int code = request("PATCH", url, json, resp, true);
  if (code != 200) Serial.printf("Write failed (%d): %s\n", code, resp.c_str());
  if (code == 401) tokenExpiresAt = 0;
  return code;
}

// Sends the current state to the real AC by infrared.
void sendToAc(int degrees) {
  if (acProtocol == decode_type_t::UNKNOWN) {
    Serial.println("AC_BRAND not recognised - no IR sent");
    return;
  }
  irAc.next.protocol = acProtocol;
  irAc.next.model    = AC_MODEL;
  irAc.next.power    = acPower;
  irAc.next.celsius  = true;
  irAc.next.degrees  = degrees;

  if      (acMode == "Dry")  irAc.next.mode = stdAc::opmode_t::kDry;
  else if (acMode == "Fan")  irAc.next.mode = stdAc::opmode_t::kFan;
  else if (acMode == "Auto") irAc.next.mode = stdAc::opmode_t::kAuto;
  else                       irAc.next.mode = stdAc::opmode_t::kCool;

  if      (acFan == "Low")    irAc.next.fanspeed = stdAc::fanspeed_t::kLow;
  else if (acFan == "Medium") irAc.next.fanspeed = stdAc::fanspeed_t::kMedium;
  else if (acFan == "High")   irAc.next.fanspeed = stdAc::fanspeed_t::kHigh;
  else                        irAc.next.fanspeed = stdAc::fanspeed_t::kAuto;

  irAc.next.swingv = stdAc::swingv_t::kAuto;
  irAc.next.swingh = stdAc::swingh_t::kOff;
  irAc.next.light  = true;
  irAc.next.beep   = true;
  irAc.next.econo  = false;
  irAc.next.filter = false;
  irAc.next.turbo  = false;
  irAc.next.quiet  = false;
  irAc.next.clean  = false;
  irAc.next.sleep  = -1;
  irAc.next.clock  = -1;

  digitalWrite(LED_PIN, HIGH);
  irAc.sendAc();
  delay(200);
  digitalWrite(LED_PIN, LOW);
  Serial.printf("IR sent to %s AC: power=%s set=%dC fan=%s mode=%s\n", AC_BRAND,
                acPower ? "ON" : "OFF", degrees, acFan.c_str(), acMode.c_str());
}

void loop5s(float room) {
  // 1. read the AC document
  String resp;
  int code = request("GET", docUrl(), "", resp, true);
  if (code != 200) {
    Serial.printf("Read failed (%d) - check AC_DOC_ID and the users/<UID> role/deviceUnitId: %s\n",
                  code, resp.c_str());
    if (code == 401) tokenExpiresAt = 0;
    showScreen(roomText(room), "Cannot read AC", "HTTP " + String(code), "check AC_DOC_ID/rules");
    return;
  }
  JsonDocument doc;
  deserializeJson(doc, resp);
  JsonVariant f = doc["fields"];

  // current confirmed state
  acPower   = f["power"]["booleanValue"] | false;
  acSetTemp = (int)numField(f["setTemperature"], acSetTemp);
  acFan     = textField(f["fanSpeed"], acFan);
  acMode    = textField(f["mode"], acMode);

  // 2. a new command from the app?
  String status = textField(f["commandStatus"], "idle");
  if (status == "pending") {
    acPower   = f["desiredPower"]["booleanValue"] | acPower;
    acSetTemp = (int)numField(f["desiredSetTemperature"], acSetTemp);
    acFan     = textField(f["desiredFanSpeed"], acFan);
    acMode    = textField(f["desiredMode"], acMode);
    Serial.printf(">>> Command from app: power=%s set=%dC fan=%s mode=%s\n",
                  acPower ? "ON" : "OFF", acSetTemp, acFan.c_str(), acMode.c_str());
    showScreen(roomText(room), ">> Command from app",
               String("Power ") + (acPower ? "ON" : "OFF") + "  Set " + acSetTemp + "C", "Fan " + acFan + "  " + acMode);
    irTemp = acSetTemp;          // start from the user's target
    lastBoostCheck = millis();
    sendToAc(irTemp);            // tell the real AC
    delay(1500);   // let people see the command arrive
  }

  // 3. report back
  JsonDocument fields;
  // (temperature is last, so it can be left out when the sensor read fails)
  const char* keysWithAck[] = {"power", "setTemperature", "fanSpeed", "mode", "lastSeen",
                               "commandStatus", "commandAckAt", "commandError", "temperature"};
  const char* keysPlain[]   = {"lastSeen", "temperature"};
  int extra = isnan(room) ? 0 : 1;
  String now = isoNow();
  if (!isnan(room)) fields["temperature"]["doubleValue"] = round(room * 10) / 10.0;
  fields["lastSeen"]["timestampValue"] = now;

  int wrote;
  if (status == "pending") {
    fields["power"]["booleanValue"]          = acPower;
    fields["setTemperature"]["integerValue"] = String(acSetTemp);
    fields["fanSpeed"]["stringValue"]        = acFan;
    fields["mode"]["stringValue"]            = acMode;
    fields["commandStatus"]["stringValue"]   = "success";
    fields["commandAckAt"]["timestampValue"] = now;
    fields["commandError"]["stringValue"]    = "";
    wrote = patchFields(fields, keysWithAck, 8 + extra);
  } else {
    wrote = patchFields(fields, keysPlain, 1 + extra);
  }

  // 4. smart cooling
  if (!acPower || irTemp < 0 || irTemp > acSetTemp) irTemp = acSetTemp;
  if (SMART_COOLING && acPower && acMode == "Cool" && !isnan(room) &&
      millis() - lastBoostCheck > BOOST_EVERY_MS) {
    lastBoostCheck = millis();
    int lowest = max(AC_MIN_TEMP, acSetTemp - BOOST_MAX_DROP);
    if (room > acSetTemp + BOOST_MARGIN && irTemp > lowest) {
      irTemp--;
      Serial.printf("Smart cooling: room %.1fC still above target %dC -> AC set to %dC\n",
                    room, acSetTemp, irTemp);
      sendToAc(irTemp);
    } else if (room <= acSetTemp && irTemp < acSetTemp) {
      irTemp++;
      Serial.printf("Smart cooling: target reached -> AC back up to %dC\n", irTemp);
      sendToAc(irTemp);
    }
  }

  // 5. status
  bool cooling = acPower && !isnan(room) && room > acSetTemp + 0.5;
  digitalWrite(LED2_PIN, acPower ? HIGH : LOW);
  String last = !acPower ? String("AC OFF")
              : irTemp < acSetTemp ? String("BOOST: AC at ") + irTemp + "C"
              : cooling ? String("COOLING...") : String("Target reached");
  showScreen(roomText(room),
             String("Power ") + (acPower ? "ON" : "OFF") + "  Set " + acSetTemp + "C",
             "Fan " + acFan + "  " + acMode,
             last);
  Serial.printf("AC: power=%s set=%dC fan=%s | room=%.1fC -> %s  (HTTP %d)\n",
                acPower ? "ON" : "OFF", acSetTemp, acFan.c_str(), room,
                !acPower ? "AC OFF" : (cooling ? "COOLING" : "TARGET REACHED"), wrote);
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(LED2_PIN, OUTPUT);
  dht.begin();
  acProtocol = strToDecodeType(AC_BRAND);
  if (!IRac::isProtocolSupported(acProtocol)) {
    Serial.printf("WARNING: AC_BRAND \"%s\" is not a supported A/C protocol\n", AC_BRAND);
    acProtocol = decode_type_t::UNKNOWN;
  } else
    Serial.printf("IR ready for %s on GPIO %d\n", AC_BRAND, IR_PIN);
  Wire.begin(21, 22);    // SDA, SCL
  oledOk = oled.begin(SSD1306_SWITCHCAPVCC, 0x3C);
  if (!oledOk) Serial.println("No OLED found (that's fine if you didn't wire one)");
  showScreen("--", "Connecting WiFi...", WIFI_SSID, "");

  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  Serial.print("Connecting to WiFi");
  unsigned long wifiStart = millis();
  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print(".");
    if (millis() - wifiStart > 20000) {
      // Not connected after 20 s: look for the hotspot and say what is wrong
      Serial.println("\nWiFi not connecting. Networks the ESP32 can see:");
      WiFi.disconnect();
      int n = WiFi.scanNetworks();
      bool found = false;
      for (int i = 0; i < n; i++) {
        Serial.printf("  %s (%d dBm)\n", WiFi.SSID(i).c_str(), WiFi.RSSI(i));
        if (WiFi.SSID(i) == WIFI_SSID) found = true;
      }
      if (found) showScreen("--", "WiFi found but", "cannot join:", "check WIFI_PASS");
      else       showScreen("--", "WiFi NOT FOUND", WIFI_SSID, "hotspot ON? 2.4GHz?");
      delay(3000);
      WiFi.begin(WIFI_SSID, WIFI_PASS);
      wifiStart = millis();
    }
  }
  Serial.println(" connected");
  showScreen("--", "WiFi connected", "Signing in...", "");

  configTime(0, 0, "pool.ntp.org");      // real clock, needed for lastSeen
  while (time(nullptr) < 1700000000) delay(200);
}

void loop() {
  if (WiFi.status() != WL_CONNECTED) { WiFi.reconnect(); delay(2000); return; }
  if (millis() > tokenExpiresAt && !signIn()) { delay(5000); return; }

  float t = dht.readTemperature();
  if (isnan(t)) Serial.println("Sensor read failed - check wiring");
  loop5s(t);
  delay(5000);
}
