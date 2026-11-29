# AC Smart Serve: UI customer + technician + ToyyibPay sandbox (satu zip)

Zip ini mengandungi app penuh `ac_smartserve` (UI customer dan technician dalam satu app), package `ac_shared`, dan demo ToyyibPay sandbox.

## Perubahan UI (16 Nov)

**Technician**
- Notifications dibuang dari sidebar, dan loceng notifikasi di bar atas pun hilang.
- Bahagian Notifications dan Language dibuang dari Settings. App jadi English sahaja untuk juruteknik.
- Quick links tinggal 3: Scheduling, My Jobs, Payments.
- Kad "Waiting for my answer" dibuang dari dashboard.
- Scheduling tak lagi kosong: ada jalur **This week** (7 hari, bilangan tugasan setiap hari), bahagian Today / Upcoming / Not yet confirmed sentiasa dipaparkan, dan bahagian baru **Recently completed** (3 tugasan terakhir yang selesai).

**Customer**
- Bahagian Notifications dibuang dari dashboard (Home).
- Menu ⋮ kanan atas tinggal 2: Profile and Settings, History (Logout kekal di bawah).
- Bahagian History (timeline) dibuang dari halaman butiran request, di bawah rating.

## Kemas kini 17 Nov (berasaskan zip v2)

- **Loceng notifikasi** kembali di bar atas technician (tidak dalam menu sisi).
- **Dark / Light mode** kini dalam menu ⋮ kanan atas, untuk customer dan technician. Butang matahari/bulan di bar atas dibuang.
- **My rating** di dashboard technician kini terus buka halaman Customer Feedback (Customer Feedback dalam Settings kekal).

## Perubahan ToyyibPay

## Apa yang ditambah

| Fail | Perubahan |
|---|---|
| `ac_smartserve/lib/features/customer/payments/toyyib_demo.dart` | Baru. Bercakap terus dengan sandbox ToyyibPay dan simpan rekod dalam Firestore `payments` |
| `ac_smartserve/lib/features/customer/payments/payment_webview.dart` | Baru. Buka halaman ToyyibPay dalam app; tutup sendiri selepas Success/Failed |
| `ac_smartserve/lib/features/customer/payments/payment_flow.dart` | 5 perubahan yang sama seperti sebelum ini (guna demo + WebView, semak status sebaik kembali) |
| `ac_smartserve/pubspec.yaml` | Tambah `webview_flutter` |
| `ac_smartserve/test/toyyib_demo_test.dart` | Ujian untuk demo |
| `ac_smartserve/.gitignore` | Tambah `toyyib.json` supaya key tak masuk GitHub |

Firestore rules **tak perlu diubah**. Rules demo yang anda Publish semalam masih terpakai.

## Cara pasang

1. Tutup VS Code. Di Task Manager, End task semua **OpenJDK Platform binary / Java**.
2. Simpan salinan folder lama dulu: tukar nama `C:\dev\ac-smartserve-user` kepada `C:\dev\ac-smartserve-user_LAMA`.
3. Buat folder baru `C:\dev\ac-smartserve-user`, kemudian extract zip ini ke dalamnya. Pastikan anda dapat:
   ```
   C:\dev\ac-smartserve-user\ac_shared
   C:\dev\ac-smartserve-user\ac_smartserve
   ```
4. **Copy `toyyib.json`** dari `C:\dev\ac-smartserve-user_LAMA\ac_smartserve\` ke `C:\dev\ac-smartserve-user\ac_smartserve\`. Fail ini tak ada dalam zip kerana ia mengandungi key anda.
5. Buka PowerShell dan jalankan:
   ```
   cd C:\dev\ac-smartserve-user\ac_smartserve
   flutter pub get
   flutter run -d 3d618e80 --dart-define-from-file=toyyib.json
   ```

## Uji

- **Customer:** Subscription → Pay → bayar dalam app → Success → terus **Payment Successful**.
- **Technician:** log masuk sebagai juruteknik → halaman Payments → bayaran tadi muncul (ditanda Test payment).
- **Servis:** juruteknik selesaikan kerja → customer Final quotation → Pay → Success.
- **Gagal:** tekan Failed di bank simulator → status Failed dan boleh bayar semula.

Folder `_LAMA` boleh dipadam bila semua dah jalan.
