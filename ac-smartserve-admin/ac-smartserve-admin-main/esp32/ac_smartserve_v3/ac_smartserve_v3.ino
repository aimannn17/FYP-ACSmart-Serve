/*
  AC SmartServe - ESP32 + WiFi + Firebase + OLED + IR to the real Midea AC

  App (tablet) -> Firestore "airConditioners" -> ESP32 -> IR LED -> AC
  AC remote -> IR receiver -> ESP32 -> Firestore (the app stays in sync)

  Wiring
    DHT11       S -> D4 (or any free pin: the sketch finds it), + -> 3V3, - -> GND
    OLED 0.96"  VCC -> 3V3, GND -> GND, SDA -> D21, SCL -> D22
                (if not found there, the sketch searches other pins and prints them)
    IR LED      D15 -> 220 ohm -> IR LED long leg, short leg -> GND
                (the IR signal goes out on D15, D2 and D13 together)
    IR receiver VS1838B, X facing you, legs down:
                left = OUT -> D18, middle = GND -> GND, right = VCC -> 3V3

  The small blue LED on the ESP32 board is not used (D2 sends IR).

  Serial Monitor (115200): type 1 to send the current state to the AC by IR (test without the app)
                           type 2 to try several AC protocols one by one (listen for the beep)
                           type 3 to send back the last AC remote signal the receiver saved

  IMPORTANT: Tools -> Partition Scheme -> "Huge APP (3MB No OTA)" (the IR receiver
  code makes the sketch too big for the default setting)

  Libraries: "DHT sensor library" (Adafruit), "ArduinoJson" (Benoit Blanchon),
             "Adafruit SSD1306" + "Adafruit GFX Library",
             "IRremoteESP8266" version 2.9.0 or newer
  Board: "ESP32 Dev Module"
*/
#include "soc/soc.h"           // to switch off the brownout reset
#include "soc/rtc_cntl_reg.h"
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
#include <IRrecv.h>
#include <IRutils.h>
#include <IRsend.h>

// ---- fill these in ----------------------------------------------------------
// Wi-Fi, Firebase and device login: kept in secrets.h (not on GitHub).
#include "secrets.h"
const char* AC_DOC_ID = "DaNghpnQGQ1AOkSZNS1W";   // airConditioners/<this id>
const char* AC_BRAND  = "COOLIX";        // the AC remote (Midea MPPA-10CRN7) sends COOLIX
const int   AC_MODEL  = 1;

// Smart cooling: room still warmer than the target -> AC set 1 C lower (max 4 C),
// back up once the room reaches the target. The target in the app never changes.
const bool          SMART_COOLING  = true;
const float         BOOST_MARGIN   = 1.0;
const int           BOOST_MAX_DROP = 4;
const int           AC_MIN_TEMP    = 16;
const unsigned long BOOST_EVERY_MS = 2UL * 60UL * 1000UL;
// -----------------------------------------------------------------------------

#define DHT_PIN       4
#define DHT_TYPE      DHT11
#define IR_PIN        15     // IR LED next to 3V3/GND/D4/D21/D22
#define IR_PIN2       13     // IR LED next to VIN/GND
#define IR_PIN3       2      // IR LED if its resistor sits under D2 (one hole off D15)
#define IR_RECV_PIN   18     // VS1838B OUT -> hole under D18 (same row as 3V3/GND/D15)
#define SCREEN_WIDTH  128
#define SCREEN_HEIGHT 64

DHT* dht = nullptr;              // created once the sensor's pin is found
int dhtPin = -1;
int oledSda = -1, oledScl = -1;
Adafruit_SSD1306 display(SCREEN_WIDTH, SCREEN_HEIGHT, &Wire, -1);
bool oledOk = false;
IRac irAc(IR_PIN);
IRac irAc2(IR_PIN2);
IRac irAc3(IR_PIN3);
IRsend rawSend1(IR_PIN);           // to send back a saved remote signal exactly as it was
IRsend rawSend2(IR_PIN2);
IRsend rawSend3(IR_PIN3);
uint16_t* savedRaw = nullptr;      // last remote signal the receiver saw
uint16_t  savedRawLen = 0;
String    savedRawName = "";
IRrecv irrecv(IR_RECV_PIN, 1024, 50, true);
decode_results irResults;
unsigned long lastIrSendAt = 0;
decode_type_t acProtocol = decode_type_t::UNKNOWN;

// Last confirmed state of the AC
bool   acPower     = false;
int    acSetTemp   = 24;
String acFan       = "Auto";
String acMode      = "Cool";
String currentUser = "Guest";    // from the AC's customerName in Firestore
int    irTemp      = -1;          // temperature actually sent to the AC (smart cooling)
unsigned long lastBoostCheck = 0;

float roomTemp = NAN;
float roomHum  = NAN;

String idToken;
unsigned long tokenExpiresAt = 0;

// ---- LEDs ------------------------------------------------------------------
void boardLed(int) {}   // D2 is now used for IR, so the board LED is not used
void ledBusy()  { boardLed(LOW);  }
void ledReady() { boardLed(HIGH); }

// ---- OLED ------------------------------------------------------------------
// Simple message screen (booting, WiFi, errors)
void showMessage(const String& l1, const String& l2, const String& l3) {
  if (!oledOk) return;
  display.clearDisplay();
  display.setTextColor(SSD1306_WHITE);
  display.setTextSize(1);
  display.setCursor(0, 0);
  display.println("=== AC-SmartServe ===");
  display.setCursor(0, 20); display.println(l1);
  display.setCursor(0, 34); display.println(l2);
  display.setCursor(0, 48); display.println(l3);
  display.display();
}

// Main screen: room temperature, humidity, user, fan
void updateOLED(const String& bottomLine) {
  if (!oledOk) return;
  display.clearDisplay();
  display.setTextColor(SSD1306_WHITE);

  display.setTextSize(1);
  display.setCursor(0, 0);
  display.println("=== AC-SmartServe ===");

  // big room temperature
  display.setTextSize(2);
  display.setCursor(0, 12);
  if (isnan(roomTemp)) display.print("--");
  else { display.print(roomTemp, 1); display.print("C"); }

  // AC state on the right
  display.setTextSize(1);
  display.setCursor(80, 12);
  display.print(acPower ? "AC ON" : "AC OFF");
  display.setCursor(80, 21);
  display.print("Set ");
  display.print(acSetTemp);
  display.print("C");

  display.setCursor(0, 33);
  display.print("Humidity: ");
  if (isnan(roomHum)) display.print("--");
  else { display.print((int)roomHum); display.print("%"); }

  display.setCursor(0, 43);
  display.print("User: ");
  display.print(currentUser.substring(0, 15));

  display.setCursor(0, 53);
  display.print(bottomLine);

  display.display();
}

String fanLine() {
  if (acPower && irTemp >= 0 && irTemp < acSetTemp)
    return "Fan: " + acFan + " BOOST " + String(irTemp) + "C";
  return "Fan: " + acFan + "  " + acMode;
}

// ---- Firebase --------------------------------------------------------------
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
  ledBusy();
  showMessage("WiFi connected", "Signing in to", "Firebase...");
  String url = String("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=") + API_KEY;
  String body = String("{\"email\":\"") + EMAIL + "\",\"password\":\"" + PASSWORD + "\",\"returnSecureToken\":true}";
  String resp;
  int code = request("POST", url, body, resp, false);
  if (code != 200) {
    Serial.printf("Sign-in failed (%d): %s\n", code, resp.c_str());
    showMessage("Firebase login", "FAILED", "check EMAIL/PASSWORD");
    return false;
  }
  JsonDocument doc;
  deserializeJson(doc, resp);
  idToken = doc["idToken"].as<String>();
  tokenExpiresAt = millis() + 50UL * 60UL * 1000UL;   // tokens last 1 h; refresh at 50 min
  Serial.println("Signed in to Firebase");
  ledReady();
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

// Sends only the listed fields (the security rules allow the device to change nothing else)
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

// ---- IR to the real AC -----------------------------------------------------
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

  irAc.next.swingv = stdAc::swingv_t::kOff;   // COOLIX swing/light are toggles: leave them alone
  irAc.next.swingh = stdAc::swingh_t::kOff;
  irAc.next.light  = false;
  irAc.next.beep   = true;
  irAc.next.econo  = false;
  irAc.next.filter = false;
  irAc.next.turbo  = false;
  irAc.next.quiet  = false;
  irAc.next.clean  = false;
  irAc.next.sleep  = -1;
  irAc.next.clock  = -1;

  irAc2.next = irAc.next;          // same command on the other IR pins
  irAc3.next = irAc.next;
  boardLed(LOW);
  irAc.sendAc();
  irAc2.sendAc();
  irAc3.sendAc();
  lastIrSendAt = millis();         // so the receiver ignores our own signal
  delay(200);
  boardLed(HIGH);
  Serial.printf("IR sent to %s AC: power=%s set=%dC fan=%s mode=%s\n", typeToString(acProtocol).c_str(),
                acPower ? "ON" : "OFF", degrees, acFan.c_str(), acMode.c_str());
}

// Serial test 2: send "power ON, Cool 24C" in several AC protocols, one by one.
// Listen to the AC: the number that makes it beep is the right protocol.
void scanProtocols() {
  const char* names[] = {"BOSCH144", "COOLIX", "MIDEA", "TCL112AC", "GREE", "KELON", "HAIER_AC"};
  const int n = sizeof(names) / sizeof(names[0]);
  decode_type_t savedProtocol = acProtocol;
  bool savedPower = acPower;
  String savedMode = acMode;
  acPower = true;
  acMode = "Cool";
  Serial.println("\nProtocol scan: keep the IR LED 1-3 cm from the AC panel and listen for a beep");
  for (int i = 0; i < n; i++) {
    decode_type_t p = strToDecodeType(names[i]);
    if (!IRac::isProtocolSupported(p)) {
      Serial.printf("Try %d: %s not supported, skipped\n", i + 1, names[i]);
      continue;
    }
    acProtocol = p;
    showMessage("IR test - beep?", "Try " + String(i + 1) + " of " + String(n), names[i]);
    Serial.printf("Try %d: %s\n", i + 1, names[i]);
    sendToAc(24);
    delay(5000);
  }
  acProtocol = savedProtocol;
  acPower = savedPower;
  acMode = savedMode;
  lastIrSendAt = millis();
  irrecv.resume();
  Serial.println("Scan done. Which Try number made the AC beep?");
  updateOLED(fanLine());
}

// Serial test 3: send back the last remote signal exactly as the receiver saw it
void replaySaved() {
  if (!savedRaw || savedRawLen == 0) {
    Serial.println("\nNo remote signal saved yet: press a button on the AC remote in front of the receiver first");
    return;
  }
  Serial.printf("\nSending the saved %s signal (%d pulses) to the AC...\n", savedRawName.c_str(), savedRawLen);
  showMessage("Sending saved", "remote signal", savedRawName);
  rawSend1.sendRaw(savedRaw, savedRawLen, 38);
  rawSend2.sendRaw(savedRaw, savedRawLen, 38);
  rawSend3.sendRaw(savedRaw, savedRawLen, 38);
  lastIrSendAt = millis();
  Serial.println("Sent. Did the AC beep?");
  delay(500);
  updateOLED(fanLine());
}

// Red LED for 1 second while the command goes out, then blue again
void runCommand(int degrees) {
  ledBusy();
  updateOLED(">> Command from app");
  sendToAc(degrees);
  delay(1000);
  ledReady();
}

// ---- every 5 seconds: read Firestore, act, report back ----------------------
void cloudTick() {
  String resp;
  int code = request("GET", docUrl(), "", resp, true);
  if (code != 200) {
    Serial.printf("Read failed (%d) - check AC_DOC_ID and the users/<UID> role/deviceUnitId: %s\n",
                  code, resp.c_str());
    if (code == 401) tokenExpiresAt = 0;
    ledBusy();
    showMessage("Cannot read AC", "HTTP " + String(code), "check AC_DOC_ID/rules");
    return;
  }
  ledReady();
  JsonDocument doc;
  deserializeJson(doc, resp);
  JsonVariant f = doc["fields"];

  acPower     = f["power"]["booleanValue"] | false;
  acSetTemp   = (int)numField(f["setTemperature"], acSetTemp);
  acFan       = textField(f["fanSpeed"], acFan);
  acMode      = textField(f["mode"], acMode);
  currentUser = textField(f["customerName"], textField(f["ownerName"], "Guest"));

  // a new command from the app?
  String status = textField(f["commandStatus"], "idle");
  if (status == "pending") {
    acPower   = f["desiredPower"]["booleanValue"] | acPower;
    acSetTemp = (int)numField(f["desiredSetTemperature"], acSetTemp);
    acFan     = textField(f["desiredFanSpeed"], acFan);
    acMode    = textField(f["desiredMode"], acMode);
    Serial.printf(">>> Command from app: power=%s set=%dC fan=%s mode=%s\n",
                  acPower ? "ON" : "OFF", acSetTemp, acFan.c_str(), acMode.c_str());
    irTemp = acSetTemp;
    lastBoostCheck = millis();
    runCommand(irTemp);
  }

  // report back
  JsonDocument fields;
  const char* keysWithAck[] = {"power", "setTemperature", "fanSpeed", "mode", "lastSeen",
                               "commandStatus", "commandAckAt", "commandError", "temperature"};
  const char* keysPlain[]   = {"lastSeen", "temperature"};
  int extra = isnan(roomTemp) ? 0 : 1;
  String now = isoNow();
  if (!isnan(roomTemp)) fields["temperature"]["doubleValue"] = round(roomTemp * 10) / 10.0;
  fields["lastSeen"]["timestampValue"] = now;

  if (status == "pending") {
    fields["power"]["booleanValue"]          = acPower;
    fields["setTemperature"]["integerValue"] = String(acSetTemp);
    fields["fanSpeed"]["stringValue"]        = acFan;
    fields["mode"]["stringValue"]            = acMode;
    fields["commandStatus"]["stringValue"]   = "success";
    fields["commandAckAt"]["timestampValue"] = now;
    fields["commandError"]["stringValue"]    = "";
    patchFields(fields, keysWithAck, 8 + extra);
  } else {
    patchFields(fields, keysPlain, 1 + extra);
  }

  // smart cooling
  if (!acPower || irTemp < 0 || irTemp > acSetTemp) irTemp = acSetTemp;
  if (SMART_COOLING && acPower && acMode == "Cool" && !isnan(roomTemp) &&
      millis() - lastBoostCheck > BOOST_EVERY_MS) {
    lastBoostCheck = millis();
    int lowest = max(AC_MIN_TEMP, acSetTemp - BOOST_MAX_DROP);
    if (roomTemp > acSetTemp + BOOST_MARGIN && irTemp > lowest) {
      irTemp--;
      Serial.printf("Smart cooling: room %.1fC above target %dC -> AC set to %dC\n",
                    roomTemp, acSetTemp, irTemp);
      sendToAc(irTemp);
    } else if (roomTemp <= acSetTemp && irTemp < acSetTemp) {
      irTemp++;
      Serial.printf("Smart cooling: target reached -> AC back up to %dC\n", irTemp);
      sendToAc(irTemp);
    }
  }

  updateOLED(fanLine());
  Serial.printf("AC: power=%s set=%dC fan=%s mode=%s user=%s | room=%.1fC hum=%.0f%%\n",
                acPower ? "ON" : "OFF", acSetTemp, acFan.c_str(), acMode.c_str(),
                currentUser.c_str(), roomTemp, roomHum);
}

// ---- OLED search: tries pins until the screen answers (address 0x3C or 0x3D) ----
bool tryOled(int sda, int scl) {
  Wire.begin(sda, scl);
  Wire.setTimeOut(20);
  for (uint8_t addr : {0x3C, 0x3D}) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) {
      Serial.printf("OLED found: SDA=D%d SCL=D%d address 0x%X\n", sda, scl, addr);
      oledSda = sda; oledScl = scl;
      return display.begin(SSD1306_SWITCHCAPVCC, addr);
    }
  }
  Wire.end();
  return false;
}

bool findOled() {
  const int pins[][2] = {{21, 22}, {23, 22}, {22, 23}, {22, 21}};   // {SDA, SCL}
  for (auto& p : pins) if (tryOled(p[0], p[1])) return true;
  // not on the usual pins: try every pair of free pins
  Serial.println("OLED not on the usual pins, searching all pins...");
  const int any[] = {21, 22, 23, 19, 5, 16, 17, 27, 14, 12, 32, 33};
  for (int sda : any)
    for (int scl : any)
      if (sda != scl && tryOled(sda, scl)) return true;
  return false;
}

// ---- DHT11 search: tries each free pin until the sensor answers ----
int findDht() {
  const int pins[] = {DHT_PIN, 21, 5, 19, 23, 14, 27, 32, 33, 16, 17, 22};
  delay(1500);                            // DHT11 needs ~1 s after power-up
  for (int round = 0; round < 2; round++) {
    for (int pin : pins) {
      if (pin == oledSda || pin == oledScl) continue;
      DHT* d = new DHT(pin, DHT_TYPE);
      d->begin();
      float t = d->readTemperature(false, true);
      if (!isnan(t)) {
        Serial.printf("DHT11 found on D%d (%.1f C)\n", pin, t);
        dht = d;
        return pin;
      }
      delete d;
      pinMode(pin, INPUT);
    }
    delay(1200);
  }
  return -1;
}

// ---- IR receiver: the AC's own remote was used -> tell the app ----------------
void reportRemoteChange() {
  JsonDocument fields;
  fields["power"]["booleanValue"]          = acPower;
  fields["setTemperature"]["integerValue"] = String(acSetTemp);
  fields["fanSpeed"]["stringValue"]        = acFan;
  fields["mode"]["stringValue"]            = acMode;
  fields["lastSeen"]["timestampValue"]     = isoNow();
  const char* keys[] = {"power", "setTemperature", "fanSpeed", "mode", "lastSeen"};
  int code = patchFields(fields, keys, 5);
  Serial.printf("Remote change sent to the app (HTTP %d)\n", code);
}

void checkIrReceiver() {
  if (!irrecv.decode(&irResults)) return;
  bool ownSignal = millis() - lastIrSendAt < 5000;   // our own IR LED, not the AC remote
  if (ownSignal && irResults.decode_type != decode_type_t::UNKNOWN) {
    Serial.printf("IR LED OK: the receiver picked up our own %s signal\n",
                  typeToString(irResults.decode_type).c_str());
  }
  if (!ownSignal && irResults.rawlen > 20) {
    if (savedRaw) delete[] savedRaw;
    savedRaw     = resultToRawArray(&irResults);
    savedRawLen  = getCorrectedRawLength(&irResults);
    savedRawName = typeToString(irResults.decode_type);
    Serial.printf("\nSaved this remote signal (%s, %d pulses). Type 3 to send it to the AC.\n",
                  savedRawName.c_str(), savedRawLen);
  }
  if (!ownSignal && irResults.decode_type != decode_type_t::UNKNOWN) {
    Serial.printf("IR received: protocol %s\n", typeToString(irResults.decode_type).c_str());
    stdAc::state_t st;
    if (irResults.decode_type == acProtocol && IRAcUtils::decodeToState(&irResults, &st)) {
      acPower   = st.power;
      acSetTemp = (int)st.degrees;
      if      (st.mode == stdAc::opmode_t::kDry)  acMode = "Dry";
      else if (st.mode == stdAc::opmode_t::kFan)  acMode = "Fan";
      else if (st.mode == stdAc::opmode_t::kAuto) acMode = "Auto";
      else if (st.mode == stdAc::opmode_t::kCool) acMode = "Cool";
      if      (st.fanspeed == stdAc::fanspeed_t::kLow || st.fanspeed == stdAc::fanspeed_t::kMin) acFan = "Low";
      else if (st.fanspeed == stdAc::fanspeed_t::kMedium) acFan = "Medium";
      else if (st.fanspeed == stdAc::fanspeed_t::kHigh || st.fanspeed == stdAc::fanspeed_t::kMax) acFan = "High";
      else    acFan = "Auto";
      irTemp = acSetTemp;
      Serial.printf("AC remote used: power=%s set=%dC fan=%s mode=%s\n",
                    acPower ? "ON" : "OFF", acSetTemp, acFan.c_str(), acMode.c_str());
      updateOLED("<< From AC remote");
      reportRemoteChange();
    } else if (irResults.decode_type != acProtocol) {
      Serial.printf("Not %s. If this is the AC remote, set AC_BRAND to \"%s\"\n",
                    AC_BRAND, typeToString(irResults.decode_type).c_str());
    }
  }
  irrecv.resume();
}

// ---- WiFi --------------------------------------------------------------------
void connectWifi() {
  ledBusy();
  showMessage("Connecting WiFi...", WIFI_SSID, "");
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  Serial.print("Connecting to WiFi");
  unsigned long wifiStart = millis();
  bool red = true;
  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    red = !red;
    boardLed(red ? HIGH : LOW);     // board LED blinks while connecting
    Serial.print(".");
    if (millis() - wifiStart > 20000) {
      Serial.println("\nWiFi not connecting. Networks the ESP32 can see:");
      WiFi.disconnect();
      int n = WiFi.scanNetworks();
      bool found = false;
      for (int i = 0; i < n; i++) {
        Serial.printf("  %s (%d dBm)\n", WiFi.SSID(i).c_str(), WiFi.RSSI(i));
        if (WiFi.SSID(i) == WIFI_SSID) found = true;
      }
      if (found) showMessage("WiFi found but", "cannot join:", "check WIFI_PASS");
      else       showMessage("WiFi NOT FOUND", WIFI_SSID, "hotspot ON? 2.4GHz?");
      delay(3000);
      WiFi.begin(WIFI_SSID, WIFI_PASS);
      wifiStart = millis();
    }
  }
  boardLed(LOW);
  Serial.println(" connected");
  showMessage("WiFi connected", WiFi.localIP().toString(), "");
}

void setup() {
  WRITE_PERI_REG(RTC_CNTL_BROWN_OUT_REG, 0);   // weak USB power must not reset the ESP32 when WiFi starts
  Serial.begin(115200);
  Serial.println("AC-SmartServe sketch version: IR on D15 + D2, receiver D18, type 2 = scan, 3 = replay remote");
  ledBusy();                              // red while booting

  oledOk = findOled();
  if (!oledOk) Serial.println("No OLED found - check the 4 OLED wires");
  showMessage("Booting...", "", "");
  showMessage("Looking for", "DHT11 sensor...", "");
  dhtPin = findDht();
  if (dhtPin < 0) {
    Serial.println("DHT11 NOT FOUND on any pin - check its 3 wires (+ to 3V3, - to GND, S to a D pin)");
    showMessage("DHT11 NOT FOUND", "check its 3 wires", "");
    dht = new DHT(DHT_PIN, DHT_TYPE);
    dht->begin();
    delay(2000);
  } else {
    showMessage("DHT11 found on", "D" + String(dhtPin), "");
    delay(1000);
  }

  acProtocol = strToDecodeType(AC_BRAND);
  if (!IRac::isProtocolSupported(acProtocol)) {
    Serial.printf("WARNING: AC_BRAND \"%s\" is not a supported A/C protocol\n", AC_BRAND);
    acProtocol = decode_type_t::UNKNOWN;
  } else {
    Serial.printf("IR ready for %s on GPIO %d, %d and %d\n", AC_BRAND, IR_PIN, IR_PIN2, IR_PIN3);
  }

  irrecv.enableIRIn();
  rawSend1.begin();
  rawSend2.begin();
  rawSend3.begin();
  Serial.printf("IR receiver on GPIO %d (press the AC remote at it)\n", IR_RECV_PIN);

  connectWifi();
  configTime(0, 0, "pool.ntp.org");       // real clock, needed for lastSeen
  while (time(nullptr) < 1700000000) delay(200);

  Serial.println("Type 1 in the Serial Monitor to send an IR test to the AC.");
}

void loop() {
  // 1. WiFi lost -> red, reconnect
  if (WiFi.status() != WL_CONNECTED) {
    ledBusy();
    showMessage("WiFi lost", "Reconnecting...", WIFI_SSID);
    WiFi.reconnect();
    delay(2000);
    return;
  }

  // 2. Firebase sign-in (again every 50 minutes)
  if (millis() > tokenExpiresAt && !signIn()) { delay(5000); return; }

  // 3. read the DHT11 every 2 seconds
  static unsigned long lastDHTRead = 0;
  if (millis() - lastDHTRead > 2000) {
    lastDHTRead = millis();
    float t = dht->readTemperature();
    float h = dht->readHumidity();
    if (isnan(t) || isnan(h)) Serial.println("Failed to read from DHT sensor!");
    else { roomTemp = t; roomHum = h; }
  }

  // 4. talk to Firebase every 5 seconds
  static unsigned long lastCloud = 0;
  if (lastCloud == 0 || millis() - lastCloud > 5000) {
    lastCloud = millis();
    cloudTick();
  }

  // 5. AC remote pressed?
  checkIrReceiver();

  // 6. Serial test: type 1 to send IR without the app
  if (Serial.available()) {
    char cmd = Serial.read();
    if (cmd == '1') {
      Serial.println("\nSerial test: sending current state to the AC...");
      runCommand(irTemp >= 0 ? irTemp : acSetTemp);
      updateOLED(fanLine());
    } else if (cmd == '2') {
      scanProtocols();
    } else if (cmd == '3') {
      replaySaved();
    }
  }

  delay(50);
}
