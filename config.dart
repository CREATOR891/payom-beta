import 'package:supabase_flutter/supabase_flutter.dart';

// Публичные данные проекта (publishable key безопасно хранить в приложении —
// доступ к данным ограничивают RLS-политики в базе).
const supabaseUrl = 'https://raukffeypzjhylmwvuql.supabase.co';
const supabaseAnonKey = 'sb_publishable_ncXh7C0iZhrJaKOKLhPf3w_HH07_YtG';

// Deep link для возврата в приложение после подтверждения почты и входа через Google.
// Этот адрес нужно добавить в Supabase: Authentication → URL Configuration → Redirect URLs.
const authRedirect = 'io.payom.app://login-callback/';

SupabaseClient get supa => Supabase.instance.client;
