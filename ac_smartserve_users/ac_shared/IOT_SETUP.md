# IoT control – what works now and what is still missing

## What works today (tested in the code, no hardware)
- Customers add their own ACs (**My Air Conditioners**).
- **IoT Control** sends a command (power, temperature 16–30 °C, fan speed, mode).
- The app saves it as the **desired** state with `commandStatus: pending`.
- Because there is no hardware yet, every unit is `simulated: true`. The app
  waits about 1.5 seconds and then plays the AC's part: it copies desired →
  confirmed and marks the command `success`. The screen clearly says **Simulated**.
- A "test a failed command" switch shows what a failure looks like.
- The admin's **IoT Monitoring** page shows the same data live.
- The security rules stop anyone except the owner (and admin) from sending
  commands, and only allow the "simulator" writes while `simulated` is true.

**Nothing physical changes.** No real air conditioner is being controlled.

## What you still need for real control
1. **Hardware per AC**
   - A Wi-Fi microcontroller, for example an **ESP32** (about RM 20–40).
   - An **IR LED + transistor** (and ideally an IR receiver to copy your
     remote's codes), because most home ACs are only controlled by their
     infrared remote. Some brands have Wi-Fi modules with their own cloud
     API instead – then you use that API rather than IR.
   - Optional: a **temperature sensor** (DHT22 / DS18B20) for the real room temperature.
   - Power supply (USB 5 V).
2. **Firmware** (Arduino IDE – you already have `.arduinoIDE` on your PC)
   - Libraries: `Firebase ESP Client` (mobizt) or the Firestore REST API,
     `IRremoteESP8266` for the AC's IR protocol.
   - Loop: listen to `airConditioners/<its id>`; when `commandStatus == 'pending'`,
     send the IR code for the desired values, then write
     `power, setTemperature, fanSpeed, mode, temperature, lastSeen`,
     `commandStatus: 'success'` (or `'failed'` + `commandError`) and `commandAckAt`.
   - Every minute, update `lastSeen` and `temperature` even with no command.
3. **A login for the device**
   - In Firebase console → Authentication, create a user for the device
     (e.g. `ac-livingroom@yourdomain.com`).
   - In Firestore create `users/<that uid>` with `role: "device"` and
     `deviceUnitId: "<the airConditioners document id>"`.
   - The rules already allow such a device to update ONLY its own unit's
     reported fields.
   - Put the device's email/password and the Firebase **Web API key** in the
     firmware. (The Web API key is not a secret; never put a service-account
     key on the device.)
4. **Switch the unit to real mode** – admin app → IoT Monitoring →
   "Real device connected". From then on the app no longer simulates; if the
   device does not answer within 20 seconds the command shows **failed**.
5. **Test** with the real AC: each command should turn to "success" within a
   few seconds and the AC should beep/change.

## Why not MQTT?
MQTT (e.g. HiveMQ, AWS IoT) is common for IoT, but it would need a second
server and a bridge to Firestore. Using Firestore directly from the ESP32
keeps one system. If you later need many devices or very fast responses,
an MQTT broker plus a Cloud Function bridge is the next step.
