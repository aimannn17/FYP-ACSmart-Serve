// Bahasa Melayu for the SERVICE LOCATION screens (address form, map,
// booking, profile) and the BEFORE / AFTER SERVICE PHOTOS of the
// technician's service report. Key = the exact English text given to tr().
const Map<String, String> malayLocationPhotos = {
  // ---------------- address form ----------------
  'Use my current location': 'Guna lokasi semasa saya',
  'Choose on map': 'Pilih pada peta',
  'Finding your location...': 'Mencari lokasi anda...',
  'Looking up the address...': 'Mencari alamat...',
  'Open settings': 'Buka tetapan',
  'Address filled in from the map. Please add your house or unit number and check the rest.':
      'Alamat diisi daripada peta. Sila tambah nombor rumah atau unit anda dan semak selebihnya.',
  'Address filled in from the map. Please check it before saving.': 'Alamat diisi daripada peta. Sila semak sebelum menyimpan.',
  'Map pin saved. The technician can open it in Google Maps.': 'Pin peta disimpan. Juruteknik boleh membukanya dalam Google Maps.',
  'Remove pin': 'Buang pin',
  'Your old address is in "Street". Please split it into the boxes below.':
      'Alamat lama anda ada dalam "Jalan". Sila pecahkan ke dalam kotak di bawah.',
  'House / unit / building no. *': 'No. rumah / unit / bangunan *',
  'e.g. No. 12, or B-3-5 Residensi Harmoni': 'cth. No. 12, atau B-3-5 Residensi Harmoni',
  'Street *': 'Jalan *',
  'e.g. Jalan Mawar 3': 'cth. Jalan Mawar 3',
  'Area / Taman (optional)': 'Kawasan / Taman (pilihan)',
  'e.g. Taman Bunga Raya': 'cth. Taman Bunga Raya',
  'Postcode *': 'Poskod *',
  'City / town *': 'Bandar / pekan *',
  'e.g. Kajang': 'cth. Kajang',
  'State *': 'Negeri *',

  // ---------------- GPS and address lookup problems ----------------
  'Location (GPS) is turned off. Turn it on in your phone settings, or type your address.':
      'Lokasi (GPS) dimatikan. Hidupkan dalam tetapan telefon anda, atau taip alamat anda.',
  'Location permission was not given. You can still type your address or choose it on the map.':
      'Kebenaran lokasi tidak diberi. Anda masih boleh menaip alamat atau memilihnya pada peta.',
  'Location permission is blocked for AC Smart. Allow it in the app settings, or type your address.':
      'Kebenaran lokasi disekat untuk AC Smart. Benarkan dalam tetapan aplikasi, atau taip alamat anda.',
  'Could not find your location in time. Go near a window or outside and try again, or choose it on the map.':
      'Lokasi anda tidak dapat dikesan dalam masa. Pergi dekat tingkap atau ke luar dan cuba lagi, atau pilih pada peta.',
  'Could not get your location on this device. Please type your address or choose it on the map.':
      'Tidak dapat mendapatkan lokasi anda pada peranti ini. Sila taip alamat anda atau pilih pada peta.',
  'Could not look up the address (no internet?). The map pin is saved; please type the address.':
      'Tidak dapat mencari alamat (tiada internet?). Pin peta telah disimpan; sila taip alamat.',
  'The address lookup is busy right now. The map pin is saved; please type the address.':
      'Carian alamat sedang sibuk sekarang. Pin peta telah disimpan; sila taip alamat.',
  'Could not read the address for this spot. The map pin is saved; please type the address.':
      'Tidak dapat membaca alamat untuk tempat ini. Pin peta telah disimpan; sila taip alamat.',

  // ---------------- map ----------------
  'This is where your phone thinks you are. Move the map so the pin is exactly on your house.':
      'Di sinilah telefon anda fikir anda berada. Gerakkan peta supaya pin tepat pada rumah anda.',
  'Move the map so the pin is exactly on your house. Pinch to zoom.':
      'Gerakkan peta supaya pin tepat pada rumah anda. Cubit untuk zum.',
  'Some map pictures could not load (no internet?). You can go back and type your address instead.':
      'Sebahagian gambar peta tidak dapat dimuatkan (tiada internet?). Anda boleh kembali dan taip alamat anda.',
  'Go to my location': 'Pergi ke lokasi saya',
  'Use this spot': 'Guna tempat ini',

  // ---------------- sign-up, profile, booking, change address ----------------
  'Where is your air conditioner? The technician uses this address. You can change it later in Settings, or for each booking.':
      'Di manakah penghawa dingin anda? Juruteknik menggunakan alamat ini. Anda boleh menukarnya kemudian dalam Tetapan, atau untuk setiap tempahan.',
  'Please complete your service address (the boxes marked in red).':
      'Sila lengkapkan alamat servis anda (kotak yang bertanda merah).',
  'Please complete the service address (the boxes marked in red).':
      'Sila lengkapkan alamat servis (kotak yang bertanda merah).',
  'Service Location': 'Lokasi Servis',
  'Service location': 'Lokasi servis',
  'Used to fill in new bookings. Changing it here does not change requests you already made.':
      'Digunakan untuk mengisi tempahan baharu. Menukarnya di sini tidak mengubah permintaan yang telah anda buat.',
  'Please wait, your saved address is still loading.': 'Sila tunggu, alamat simpanan anda masih dimuatkan.',
  'Where should the technician go?': 'Ke mana juruteknik perlu pergi?',
  'My saved address': 'Alamat simpanan saya',
  'A different address for this booking': 'Alamat lain untuk tempahan ini',
  'Also save this as my address': 'Simpan juga sebagai alamat saya',
  'Save this as my address for next time': 'Simpan ini sebagai alamat saya untuk kali seterusnya',
  'Problem': 'Masalah',
  'Change address': 'Tukar alamat',
  'Service location for {code}': 'Lokasi servis untuk {code}',
  'You can change this until the technician starts the work.':
      'Anda boleh menukar ini sehingga juruteknik memulakan kerja.',
  'Save address': 'Simpan alamat',
  'Address updated for {code}.': 'Alamat dikemas kini untuk {code}.',

  // ---------------- service report photos (technician) ----------------
  'Service Photos': 'Foto Servis',
  'Both photos are required. They are saved to this job as soon as you take them.':
      'Kedua-dua foto diperlukan. Foto disimpan pada tugasan ini sebaik sahaja anda mengambilnya.',
  'Add the {photos} photo to submit the report.': 'Tambah foto {photos} untuk menghantar laporan.',
  ' and ': ' dan ',
  'Take this before you start working on the AC.': 'Ambil foto ini sebelum anda mula membuat kerja pada AC.',
  'Take this after you finish, showing the result.': 'Ambil foto ini selepas anda siap, untuk menunjukkan hasilnya.',
  'Take photo': 'Ambil foto',
  'Retake': 'Ambil semula',
  'Upload from gallery': 'Muat naik dari galeri',
  'Try the upload again': 'Cuba muat naik semula',
  'Preparing photo...': 'Menyediakan foto...',
  'Uploading {size}...': 'Memuat naik {size}...',
  '{photo} photo saved.': 'Foto {photo} disimpan.',
  'Upload failed: {error}': 'Muat naik gagal: {error}',
  'Taken by {name}. Please take it again yourself.': 'Diambil oleh {name}. Sila ambil semula sendiri.',
  'AC Smart is not allowed to use the camera. Allow it in the phone settings, or upload a photo from the gallery.':
      'AC Smart tidak dibenarkan menggunakan kamera. Benarkan dalam tetapan telefon, atau muat naik foto dari galeri.',
  'AC Smart is not allowed to open your photos. Allow it in the phone settings, or take a photo with the camera.':
      'AC Smart tidak dibenarkan membuka foto anda. Benarkan dalam tetapan telefon, atau ambil foto dengan kamera.',
  'No camera was found on this device. Upload a photo from the gallery instead.':
      'Tiada kamera ditemui pada peranti ini. Sila muat naik foto dari galeri.',
  'Could not open the camera or gallery. Please try again.': 'Tidak dapat membuka kamera atau galeri. Sila cuba lagi.',
  'This file is not a photo we can read. Please choose a JPG or PNG photo.':
      'Fail ini bukan foto yang boleh kami baca. Sila pilih foto JPG atau PNG.',
  'This photo is too large to save. Please take it again.': 'Foto ini terlalu besar untuk disimpan. Sila ambil semula.',
  'This photo could not be prepared. Please try again or choose another photo.':
      'Foto ini tidak dapat disediakan. Sila cuba lagi atau pilih foto lain.',
  'Service in progress. Open the service report now to take the Before Service photo. Take the After Service photo when you finish, then submit the report.':
      'Servis sedang berjalan. Buka laporan servis sekarang untuk mengambil foto Sebelum Servis. Ambil foto Selepas Servis apabila anda siap, kemudian hantar laporan.',
  'The report and both photos will be sent to {customer} and {code} will be marked as Completed. You cannot change the report or the photos afterwards.':
      'Laporan dan kedua-dua foto akan dihantar kepada {customer} dan {code} akan ditanda sebagai Selesai. Anda tidak boleh mengubah laporan atau foto selepas itu.',
};
