/// Passed in at build time: flutter run --dart-define-from-file=env/local.json
/// The publishable key is meant to ship inside apps; the database rules do the protecting.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseKey = String.fromEnvironment('SUPABASE_KEY');
