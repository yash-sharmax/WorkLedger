// Supabase connection for the Staff Manager app.
// Uses ONLY the publishable (anon) key. NEVER put the service_role key here.
class SupabaseConfig {
  static const String url = 'https://bsbmawulhfzuoiogfojx.supabase.co';
  static const String anonKey =
      'sb_publishable_GeG8t-a8eY2bHSqvi5ymng_Vap-xF-s';

  /// Where email links (password reset + sign-up confirmation) land
  /// on web. Must stay in the Supabase project's Redirect URLs.
  static const String authRedirectUrl =
      'https://www.yslabs.xyz/staffmanager/';
}
