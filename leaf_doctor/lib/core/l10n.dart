/// Bangla first, English second. One map instead of ARB files: ~60 strings, two languages.
library;

const _bnDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];

/// "83%" -> "৮৩%" when the app is in Bangla.
String digits(Object v, String lang) {
  final s = v.toString();
  if (lang != 'bn') return s;
  return s.replaceAllMapped(RegExp(r'[0-9]'), (m) => _bnDigits[int.parse(m[0]!)]);
}

/// Never 100%: no photo is that certain.
String pct(double p, String lang) => digits('${(p * 100).round().clamp(0, 99)}%', lang);

const Map<String, Map<String, String>> _t = {
  'app_title': {'bn': 'পাতা ডাক্তার', 'en': 'Leaf Doctor'},
  'greeting': {'bn': 'আসসালামু আলাইকুম', 'en': 'Welcome'},
  'home_prompt': {'bn': 'কোন ফসলের পাতা দেখাতে চান?', 'en': 'Which crop is the leaf from?'},
  'check_leaf': {'bn': 'পাতা পরীক্ষা করুন', 'en': 'Check a leaf'},
  'history': {'bn': 'আগের পরীক্ষা', 'en': 'Past checks'},
  'no_history': {'bn': 'এখনো কোনো পরীক্ষা হয়নি', 'en': 'No checks yet'},
  'settings': {'bn': 'সেটিংস', 'en': 'Settings'},
  'online': {'bn': 'সার্ভারের সাথে যুক্ত', 'en': 'Connected to server'},
  'offline': {'bn': 'অফলাইন — ফোনেই পরীক্ষা হবে', 'en': 'Offline — the phone will check'},
  'no_model_offline': {'bn': 'অফলাইন, আর ফোনে মডেল নেই — ইন্টারনেট চালু করুন', 'en': 'Offline and no model on the phone — turn on the internet'},
  'tips_title': {'bn': 'ভালো ছবির জন্য', 'en': 'For a good photo'},
  'tip1': {'bn': 'একটি পাতা, কাছ থেকে — পুরো ফ্রেম ভরে', 'en': 'One leaf, close up, filling the frame'},
  'tip2': {'bn': 'দিনের আলোয়, ছায়া ছাড়া', 'en': 'In daylight, without shadow'},
  'tip3': {'bn': 'রোগের দাগ যেন স্পষ্ট দেখা যায়', 'en': 'Make sure the spots are sharp'},
  'photos': {'bn': 'ছবি', 'en': 'Photos'},
  'camera': {'bn': 'ছবি তুলুন', 'en': 'Take photo'},
  'gallery': {'bn': 'গ্যালারি', 'en': 'Gallery'},
  'examine': {'bn': 'পরীক্ষা করুন', 'en': 'Examine'},
  'examining': {'bn': 'পরীক্ষা চলছে…', 'en': 'Examining…'},
  'max_photos': {'bn': 'একই গাছের সর্বোচ্চ ৩টি ছবি', 'en': 'Up to 3 photos of the same plant'},
  'result': {'bn': 'ফলাফল', 'en': 'Result'},
  'v_disease': {'bn': 'রোগের লক্ষণ পাওয়া গেছে', 'en': 'Signs of disease found'},
  'v_likely': {'bn': 'সম্ভবত', 'en': 'Probably'},
  'or': {'bn': 'অথবা', 'en': 'or'},
  'likely_note': {
    'bn': 'পুরোপুরি নিশ্চিত নয়। নিচের লক্ষণগুলো পাতার সাথে মিলিয়ে দেখুন।',
    'en': 'Not certain. Compare the signs below with your leaf.'},
  'v_healthy': {'bn': 'পরিচিত কোনো রোগ পাওয়া যায়নি', 'en': 'No known disease found'},
  'v_not_sure': {'bn': 'নিশ্চিত হতে পারছি না', 'en': 'Not sure'},
  'v_wrong_crop': {'bn': 'ফসল মিলছে না', 'en': 'Crop does not match'},
  'healthy_note': {
    'bn': 'এই অ্যাপ যে রোগগুলো চেনে তার কোনোটি পাওয়া যায়নি। গাছ অসুস্থ মনে হলে কৃষি কর্মকর্তার পরামর্শ নিন।',
    'en': 'None of the diseases this app knows was found. If the plant still looks unwell, ask your agriculture officer.'},
  'not_sure_note': {
    'bn': 'একটি পাতা কাছ থেকে, দিনের আলোয় আবার ছবি তুলুন। তাতেও না হলে বিশেষজ্ঞকে জিজ্ঞাসা করুন।',
    'en': 'Take another photo of one leaf, close up, in daylight. If that fails too, ask an expert.'},
  'wrong_crop_note': {'bn': 'ছবিটি {crop} পাতার মতো দেখাচ্ছে না। ফসল ঠিক আছে কি না দেখুন।', 'en': 'This does not look like a {crop} leaf. Check the crop you chose.'},
  'lesions_note': {'bn': 'বাক্সগুলো পাতার ক্ষতিগ্রস্ত জায়গা দেখাচ্ছে ({n}টি)', 'en': 'The boxes show damaged parts of the leaf ({n})'},
  'confidence': {'bn': 'নিশ্চয়তা', 'en': 'Confidence'},
  'other_possibilities': {'bn': 'অন্য সম্ভাবনা', 'en': 'Other possibilities'},
  'what_is_it': {'bn': 'এটা কী', 'en': 'What it is'},
  'first_steps': {'bn': 'এখনই যা করবেন', 'en': 'What to do first'},
  'no_advice': {'bn': 'এই রোগের বিস্তারিত তথ্য এখনো যোগ হয়নি। কৃষি কল সেন্টারে ফোন করুন।', 'en': 'Details for this disease are not added yet. Call the Krishi Call Centre.'},
  'source': {'bn': 'তথ্যসূত্র', 'en': 'Source'},
  'listen': {'bn': 'শুনুন', 'en': 'Listen'},
  'ask_expert': {'bn': 'বিশেষজ্ঞকে জিজ্ঞাসা করুন', 'en': 'Ask an expert'},
  'call_helpline': {'bn': 'কৃষি কল সেন্টার', 'en': 'Krishi Call Centre'},
  'was_right': {'bn': 'ফলাফল কি ঠিক ছিল?', 'en': 'Was this right?'},
  'yes': {'bn': 'হ্যাঁ', 'en': 'Yes'},
  'no': {'bn': 'না', 'en': 'No'},
  'thanks': {'bn': 'ধন্যবাদ — এতে অ্যাপ আরও ভালো হবে', 'en': 'Thank you — this makes the app better'},
  'rice_answer': {'bn': 'ফোনেই উত্তর — শুধু ধানের জন্য তৈরি মডেল থেকে, ইন্টারনেট লাগেনি', 'en': 'Answered on this phone by the rice model; no internet needed'},
  'offline_answer': {'bn': 'অফলাইন উত্তর — ইন্টারনেট এলে সার্ভার আবার দেখবে', 'en': 'Offline answer — the server will re-check when online'},
  'expert_title': {'bn': 'বিশেষজ্ঞের সাথে কথা', 'en': 'Talk to an expert'},
  'expert_hint': {'bn': 'আপনার প্রশ্ন লিখুন (যেমন: কত দিন ধরে, কতটা জমিতে)', 'en': 'Write your question (e.g. since when, how much of the field)'},
  'send': {'bn': 'পাঠান', 'en': 'Send'},
  'waiting_expert': {'bn': 'বিশেষজ্ঞের উত্তরের অপেক্ষা', 'en': 'Waiting for the expert'},
  'needs_online': {'bn': 'এর জন্য ইন্টারনেট দরকার', 'en': 'This needs the internet'},
  'language': {'bn': 'ভাষা', 'en': 'Language'},
  'server_url': {'bn': 'সার্ভারের ঠিকানা', 'en': 'Server address'},
  'district': {'bn': 'জেলা (ঐচ্ছিক)', 'en': 'District (optional)'},
  'about': {'bn': 'অ্যাপ সম্পর্কে', 'en': 'About'},
  'about_body': {
    'bn': 'এই অ্যাপ একটি থিসিস প্রকল্প। এটি কৃষি কর্মকর্তার বিকল্প নয়। ফলাফল নিশ্চিত না হলে অ্যাপ "নিশ্চিত নই" বলে।',
    'en': 'This app is a thesis project. It does not replace an agriculture officer. When unsure, it says so.'},
  'measured': {'bn': 'মাঠের ছবিতে মাপা নির্ভুলতা', 'en': 'Accuracy measured on field photos'},
  'not_measured': {'bn': 'এখনো মাপা হয়নি', 'en': 'not measured yet'},
  'delete': {'bn': 'মুছে ফেলুন', 'en': 'Delete'},
  'deleting': {'bn': 'মুছে ফেলা হচ্ছে…', 'en': 'Deleting…'},
  'delete_offline': {'bn': 'মোছা হয়নি — ইন্টারনেট চালু করে আবার চেষ্টা করুন', 'en': 'Not deleted — turn on the internet and try again'},
  'delete_busy': {'bn': 'মোছা হয়নি — সার্ভার সাড়া দিচ্ছে না, একটু পরে আবার চেষ্টা করুন',
      'en': 'Not deleted — the server is not answering; try again in a minute'},
  'swipe_to_delete': {'bn': 'মুছতে পরীক্ষাটি বাঁ দিকে সরান', 'en': 'To delete a check, swipe it to the left'},
  'privacy': {
    // main.py keeps a <=640 px copy of each check's first photo with the area name for the expert desk and deletes
    // it with the check (History swipe), with its copy in the Hugging Face dataset if FARMER_HF_REPO is set. A
    // labelled photo also goes into export.zip: a zip already downloaded for training cannot be called back.
    'bn': 'কোনো অ্যাকাউন্ট লাগে না। ছবি পাঠানোর আগে অবস্থান (GPS) তথ্য মুছে ফেলা হয়। বিশেষজ্ঞ যেন দেখতে পারেন, তাই সার্ভার এলাকার নামসহ ছবির একটি কপি রাখে; ‘আগের পরীক্ষা’ থেকে মুছলে সেই কপিও মুছে যায়। বিশেষজ্ঞের যাচাই করা ছবি অ্যাপকে আরও ভালো করে শেখাতে ব্যবহার হতে পারে; শেখানোর জন্য আগেই নেওয়া কপি মুছলেও থেকে যায়। এলাকা খুঁজতে আপনার লেখা নাম, আর আবহাওয়ার জন্য শুধু এলাকার কেন্দ্রের অবস্থান Open-Meteo-তে যায়।',
    'en': 'No account needed. Photos are sent without location (GPS) data. The server keeps a copy with your area name so an expert can see it; deleting the check in Past checks deletes that copy. Photos an expert has checked may be used to train the app; a copy already taken for training stays even after you delete the check. To find your area, the name you type goes to Open-Meteo; for the weather, only the location of the area\'s centre is sent.'},
  'error': {'bn': 'সমস্যা হয়েছে', 'en': 'Something went wrong'},
  'retry': {'bn': 'আবার চেষ্টা করুন', 'en': 'Try again'},
  'choose_crop_first': {'bn': 'আগে ফসল বেছে নিন', 'en': 'Choose the crop first'},
  'any_crop': {'bn': 'জানি না', 'en': "I don't know"},
  'library': {'bn': 'রোগ ও প্রতিকার', 'en': 'Diseases and remedies'},
  'library_sub': {'bn': 'ফসল বেছে রোগ ও করণীয় দেখুন — ইন্টারনেট ছাড়াও', 'en': 'Browse diseases and what to do, by crop, even offline'},
  'get_android_app': {'bn': 'অ্যান্ড্রয়েড অ্যাপ নামান', 'en': 'Get the Android app'},
  'get_android_app_sub': {'bn': 'অ্যান্ড্রয়েড ফোনের জন্য (ফাইল ~৮৪ MB)', 'en': 'For Android phones (file ~84 MB)'},
  'check_this_crop': {'bn': 'এই ফসলের পাতা পরীক্ষা করুন', 'en': 'Check a leaf of this crop'},
  // Plantix-style home, crop picker, weather
  'tab_home': {'bn': 'হোম', 'en': 'Home'},
  'tab_library': {'bn': 'রোগ-বালাই', 'en': 'Diseases'},
  'my_crops': {'bn': 'আমার ফসল', 'en': 'My crops'},
  'pick_crops_title': {'bn': 'আপনি কোন কোন ফসল চাষ করেন?', 'en': 'Which crops do you grow?'},
  'pick_crops_sub': {'bn': 'এক বা একাধিক বেছে নিন — পরে বদলানো যাবে', 'en': 'Pick one or more — you can change this later'},
  'pick_crops_btn': {'bn': 'ফসল বেছে নিন', 'en': 'Choose your crops'},
  'continue': {'bn': 'চালিয়ে যান', 'en': 'Continue'},
  'edit': {'bn': 'বদলান', 'en': 'Edit'},
  'heal_title': {'bn': 'ফসলের রোগ চিনুন', 'en': 'Find out what is wrong'},
  'step_photo': {'bn': 'ছবি তুলুন', 'en': 'Take a photo'},
  'step_result': {'bn': 'ফল দেখুন', 'en': 'See the result'},
  'step_remedy': {'bn': 'প্রতিকার জানুন', 'en': 'Get the remedy'},
  'photo_of_crop': {'bn': '{crop} পাতার ছবি তুলুন', 'en': 'Photograph a {crop} leaf'},
  'weather': {'bn': 'আবহাওয়া', 'en': 'Weather'},
  'set_place': {'bn': 'আপনার এলাকা বেছে নিন', 'en': 'Choose your area'},
  'set_place_sub': {'bn': 'আবহাওয়া আর স্প্রে করার সময় দেখতে; বিশেষজ্ঞও আপনার অঞ্চল জানবেন',
    'en': 'To see the weather and when to spray; the expert also learns your region'},
  'place_hint': {'bn': 'জেলা/উপজেলা', 'en': 'District or upazila'}, // one line: bn from 320 dp, en from 360 dp
  'search': {'bn': 'খুঁজুন', 'en': 'Search'},
  // the geocoder knows few Bangla spellings (কক্সবাজার: 0 results, Cox's Bazar: several)
  'no_place': {'bn': 'কিছু পাওয়া যায়নি — অন্য বানানে বা ইংরেজিতে লিখুন (যেমন Gazipur)',
    'en': 'Nothing found — try another spelling or the English name'},
  'area': {'bn': 'এলাকা', 'en': 'Area'},
  'not_set': {'bn': 'বেছে নেওয়া হয়নি', 'en': 'not chosen'},
  'spray': {'bn': 'স্প্রে করার জন্য', 'en': 'For spraying'},
  'spray_good': {'bn': 'ভালো সময়', 'en': 'Good time'},
  'spray_fair': {'bn': 'মোটামুটি', 'en': 'Fair'},
  'spray_bad': {'bn': 'এখন নয়', 'en': 'Not now'},
  'r_night': {'bn': 'রাতের সময়', 'en': 'night time'},
  'r_rain': {'bn': 'বৃষ্টির সম্ভাবনা', 'en': 'rain likely'},
  'r_wind': {'bn': 'বাতাস বেশি', 'en': 'too windy'},
  'r_calm': {'bn': 'বাতাস একেবারে স্থির', 'en': 'no wind at all'},
  'r_hot': {'bn': 'গরম ও শুকনো বাতাস', 'en': 'hot, dry air'},
  'weather_old': {'bn': 'পূর্বাভাসটি পুরোনো — নতুনটি পেতে ইন্টারনেট চালু করে নিচে টানুন',
    'en': 'This forecast is out of date — turn on the internet and pull down for a new one'},
  'weather_none': {'bn': 'আবহাওয়া পাওয়া যায়নি — নিচে টেনে আবার চেষ্টা করুন', 'en': 'No weather yet — pull down to try again'},
  'next_good': {'bn': 'ভালো সময়: {time}', 'en': 'Good from {time}'},
  // where the forecast ends: an hour would read as "good from then", and the last one is always 11 pm (night)
  'no_good_today': {'bn': 'আজ আর ভালো সময় নেই', 'en': 'No good time left today'},
  'no_good_2days': {'bn': 'আজ ও আগামীকাল ভালো সময় নেই', 'en': 'No good time today or tomorrow'},
  'rain_chance': {'bn': 'বৃষ্টি', 'en': 'Rain'},
  'wind': {'bn': 'বাতাস', 'en': 'Wind'},
  'humidity': {'bn': 'আর্দ্রতা', 'en': 'Humidity'},
  'updated': {'bn': 'হালনাগাদ {time}', 'en': 'Updated {time}'},
  'weather_credit': {'bn': 'আবহাওয়া:', 'en': 'Weather:'},
  'places_credit': {'bn': 'স্থানের নাম:', 'en': 'Place names:'},
  'spray_by_app': {'bn': 'স্প্রের পরামর্শ পূর্বাভাস থেকে এই অ্যাপের নিজের হিসাব।',
    'en': "The spray advice is this app's own estimate from the forecast."},
  'possible_problems': {'bn': 'সম্ভাব্য সমস্যা', 'en': 'Possible problems'},
  'possible_note': {
    'bn': 'নিশ্চিত নয়। নিচের লক্ষণগুলো পাতার সাথে মিলিয়ে দেখুন; না মিললে বিশেষজ্ঞকে ছবি পাঠান।',
    'en': 'Not certain. Compare these signs with your leaf; if none match, send the photo to an expert.'},
};

String tr(String key, String lang) => _t[key]?[lang] ?? _t[key]?['en'] ?? key;

/// "সকাল ৮টা" / "8 am".
String clock(DateTime t, String lang) {
  final h = t.hour, h12 = h % 12 == 0 ? 12 : h % 12;
  if (lang != 'bn') return '$h12 ${h < 12 ? 'am' : 'pm'}';
  final part = h < 4 ? 'রাত' : h < 6 ? 'ভোর' : h < 12 ? 'সকাল' : h < 15 ? 'দুপুর' : h < 18 ? 'বিকাল' : h < 20 ? 'সন্ধ্যা' : 'রাত';
  return '$part ${digits(h12, lang)}টা';
}

/// WMO weather code -> words (the codes Open-Meteo uses).
String weatherText(int code, String lang) {
  final (bn, en) = switch (code) {
    0 => ('পরিষ্কার আকাশ', 'Clear sky'),
    1 || 2 => ('আংশিক মেঘলা', 'Partly cloudy'),
    3 => ('মেঘলা', 'Cloudy'),
    45 || 48 => ('কুয়াশা', 'Fog'),
    >= 51 && <= 57 => ('গুঁড়ি গুঁড়ি বৃষ্টি', 'Drizzle'),
    >= 61 && <= 67 || >= 80 && <= 82 => ('বৃষ্টি', 'Rain'),
    >= 95 => ('বজ্রসহ বৃষ্টি', 'Thunderstorm'),
    _ => ('মেঘলা', 'Cloudy'),
  };
  return lang == 'bn' ? bn : en;
}
