/// Passed in at build time: flutter run --dart-define-from-file=env/local.json
/// The publishable key is meant to ship inside apps; the database rules do the protecting.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseKey = String.fromEnvironment('SUPABASE_KEY');

/// Where people get the app. The page itself is docs/index.html.
const downloadPage = 'https://tadipro250.github.io/aaruush-crew';
