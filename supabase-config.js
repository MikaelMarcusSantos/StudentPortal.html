// ARMMS - Supabase connection
// 1) Paste your Project URL and anon public key below (Supabase > Project Settings > API).
// 2) NEVER paste the "service_role" key here. The anon key is meant to be public.
// 3) In your HTML, load the Supabase library BEFORE this file:
//      <script src="https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2"></script>
//      <script src="css/supabase-config.js"></script>

const SUPABASE_URL = "https://zrgzuyuydotoihxkrvla.supabase.co";
const SUPABASE_ANON_KEY = "sb_publishable_5Qqy3hAP1IqZS-L6IDWQog_eOun3N5r";

const supabaseClient = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY);

// Users sign in with an ID number, not a real email.
// We turn the ID into a hidden email address that Supabase uses for login:
//   student  2026-00123  ->  2026-00123@armms.school
//   teacher  T-0001      ->  t-0001@armms.school
//   parent   child's ID  ->  p-2026-00123@armms.school   (password = the access code)
const ID_EMAIL_DOMAIN = "armms.school";

function loginEmail(role, idNumber) {
  const id = String(idNumber).trim().toLowerCase();
  const loginId = role === "parent" ? id.replace(/^p-/, "") : id;
  return (role === "parent" ? "p-" + loginId : loginId) + "@" + ID_EMAIL_DOMAIN;
}

// Example sign-in:
//   const { data, error } = await supabaseClient.auth.signInWithPassword({
//     email: loginEmail("student", "2026-00123"),
//     password: "the-password",
//   });