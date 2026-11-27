/*
  AC SmartServe - ESP32 as a REAL device for one AC in the app.

  It works with the app's own "airConditioners" collection, so the
  customer app and the admin IoT Monitoring page show it with no app
  changes. The ESP32 + DHT11 stands in for the air conditioner.

  Wiring
    DHT11 module   + -> 3V3,  - -> GND,  S -> D4 (GPIO 4)
    "AC" light     built-in blue LED (GPIO 2), or an LED on D26 (GPIO 26)
                   through a 220 ohm resistor (short leg to GND)
    OLED 0.96" (optional, the AC's front display)
                   GND -> GND, VCC -> 3V3, SCL -> D22, SDA -> D21

  Every 5 seconds it:
    1. reads the room temperature from the DHT11
    2. reads its AC document from Firestore
    3. if the app sent a command (commandStatus = "pending"), it applies
       desiredPower / desiredSetTemperature / desiredFanSpeed / desiredMode,
       and reports them back with commandStatus = "success"
    4. reports temperature + lastSeen
    5. acts like a thermostat: light ON while power is on and the room is
       warmer than the set temperature, OFF otherwise

  Firebase setup (once):
    - Authentication user for the device, e.g. device@example.com
    - Firestore users/<that user's UID>:  role = "device",
                                          deviceUnitId = <AC_DOC_ID below>
    - In the admin app IoT page, switch that AC to "Real device connected"

  Libraries: "DHT sensor library" (Adafruit), "ArduinoJson" (Benoit Blanchon),
             "Adafruit SSD1306" (+ "Adafruit GFX Library") for the OLED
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

// ---- fill these in ----------------------------------------------------------
// Wi-Fi, Firebase and device login: kept in secrets.h (not on GitHub).
#include "secrets.h"
const char* AC_DOC_ID = "DaNghpnQGQ1AOkSZNS1W";   // airConditioners/<this id>
// -----------------------------------------------------------------------------

#define DHT_PIN   4
#define DHT_TYPE  DHT11      // change to DHT22 if you use that sensor
#define LED_PIN   2
#define LED2_PIN  26

DHT dht(DHT_PIN, DHT_TYPE);
Adafruit_SSD1306 oled(128, 64, &Wire, -1);
bool oledOk = false;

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

  // 4. thermostat
  bool cooling = acPower && !isnan(room) && room > acSetTemp + 0.5;
  digitalWrite(LED_PIN, cooling ? HIGH : LOW);
  digitalWrite(LED2_PIN, cooling ? HIGH : LOW);
  showScreen(roomText(room),
             String("Power ") + (acPower ? "ON" : "OFF") + "  Set " + acSetTemp + "C",
             "Fan " + acFan + "  " + acMode,
             !acPower ? "AC OFF" : (cooling ? "COOLING..." : "Target reached"));
  Serial.printf("AC: power=%s set=%dC fan=%s | room=%.1fC -> %s  (HTTP %d)\n",
                acPower ? "ON" : "OFF", acSetTemp, acFan.c_str(), room,
                !acPower ? "AC OFF" : (cooling ? "COOLING" : "TARGET REACHED"), wrote);
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_PIN, OUTPUT);
  pinMode(LED2_PIN, OUTPUT);
  dht.begin();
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
