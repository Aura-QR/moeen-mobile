/// Ministry of Education mailboxes end with `moe.gov.sa`; their confirmation
/// message lands in the ministry Outlook inbox, not in a personal mail app.
bool isMinistryEmail(String? email) {
  if (email == null) return false;
  return email.trim().toLowerCase().endsWith('moe.gov.sa');
}
