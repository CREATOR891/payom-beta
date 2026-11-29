-- Run this once in Supabase Dashboard > SQL Editor.
-- Adds an optional public profile bio field.
alter table public.profiles
  add column if not exists description text not null default '';
