/// Οι κοινές ρυθμίσεις που αφήνουν ίχνος στο Ιστορικό, με το όνομα που
/// διαβάζει ο χρήστης (απόφαση 10/12/2026, «ελάχιστη καταγραφή»).
///
/// **Μόνο όσες αλλάζει άνθρωπος.** Ο ίδιος πίνακας κρατά και εσωτερικά
/// σημάδια της εφαρμογής («έγινε η μετάπτωση»), προσωρινά δεδομένα και τη
/// λογιστική των αντιγράφων ασφαλείας, που γράφεται μόνη της σε κάθε
/// αντίγραφο· αν γράφονταν κι αυτά, το Ιστορικό θα πνιγόταν. Ό,τι δεν είναι
/// εδώ δεν γράφεται.
///
/// Το Ιστορικό κρατά μόνο **ποια** ρύθμιση άλλαξε, ποιος και πότε — **ποτέ
/// την τιμή**: ανάμεσά τους είναι κλειδιά API.
///
/// Τα κλειδιά γράφονται εδώ ωμά, γιατί κάποια ζουν σε περιοχές που ο πυρήνας
/// δεν εισάγει· το τεστ της λίστας δένει κάθε σταθερά με τη γραμμή της.
const Map<String, String> kAuditedSettingLabels = {
  // Κοινές ρυθμίσεις (SharedSettingKeys).
  'audit_retention_config_v1': 'Εκκαθάριση Ιστορικού',
  'update_folder_path': 'Φάκελος ενημερώσεων',
  'department_custom_palette_slots_v2': 'Χρώματα τμημάτων',
  'database_staleness_days_v1': 'Ημέρες ώσπου η βάση θεωρείται παλιά',
  'mass_deletion_warning_percent_v1': 'Όριο προειδοποίησης μαζικής διαγραφής',
  // Βάση.
  'database_label': 'Όνομα βάσης',
  // Lansweeper.
  'lansweeper_url': 'Διεύθυνση Lansweeper',
  'lansweeper_api_url': 'Διεύθυνση API Lansweeper',
  'lansweeper_api_key': 'Κλειδί API Lansweeper',
  'lansweeper_ticket_view_url': 'Διεύθυνση προβολής αιτήματος Lansweeper',
  'lansweeper_open_ticket_after_api_submit':
      'Άνοιγμα αιτήματος μετά την αποστολή στο Lansweeper',
  'lansweeper_ticket_submit_config': 'Ρυθμίσεις αποστολής αιτημάτων Lansweeper',
  'lansweeper_inventory_report_url': 'Διεύθυνση αναφοράς απογραφής Lansweeper',
  // Gemini.
  'gemini_api_key': 'Κλειδί Gemini',
  'gemini_endpoint': 'Διεύθυνση Gemini',
  'gemini_primary_model': 'Κύριο μοντέλο Gemini',
  'gemini_fallback_enabled': 'Χρήση εφεδρικού μοντέλου Gemini',
  'gemini_fallback_model': 'Εφεδρικό μοντέλο Gemini',
};
