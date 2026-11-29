-- PAYOM 2.1: message editing, per-user hiding and disappearing-message timer.
-- Run once in Supabase SQL Editor. This migration is additive.

alter table public.messages
  add column if not exists edited_at timestamptz,
  add column if not exists expires_at timestamptz,
  add column if not exists view_once boolean not null default false,
  add column if not exists viewed_at timestamptz;

create table if not exists public.message_deletions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

alter table public.message_deletions enable row level security;

drop policy if exists message_deletions_select_own on public.message_deletions;
create policy message_deletions_select_own
  on public.message_deletions for select
  to authenticated using (user_id = (select auth.uid()));

drop policy if exists message_deletions_insert_own on public.message_deletions;
create policy message_deletions_insert_own
  on public.message_deletions for insert
  to authenticated with check (user_id = (select auth.uid()));

drop policy if exists message_deletions_delete_own on public.message_deletions;
create policy message_deletions_delete_own
  on public.message_deletions for delete
  to authenticated using (user_id = (select auth.uid()));

grant select, insert, delete on public.message_deletions to authenticated;

create or replace function public.set_disappearing_timer(
  p_conversation_id uuid,
  p_seconds integer
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_seconds not in (0, 10, 30, 60, 300, 3600, 86400, 604800) then
    raise exception 'Unsupported disappearing timer';
  end if;

  update public.conversations c
  set disappearing_seconds = p_seconds,
      updated_at = now()
  where c.id = p_conversation_id
    and exists (
      select 1 from public.conversation_members cm
      where cm.conversation_id = c.id
        and cm.user_id = auth.uid()
        and cm.left_at is null
    );

  if not found then
    raise exception 'Conversation not found or access denied';
  end if;
end;
$$;

create or replace function public.hide_message_for_me(p_message_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.messages m
    where m.id = p_message_id
      and exists (
        select 1 from public.conversation_members cm
        where cm.conversation_id = m.conversation_id
          and cm.user_id = auth.uid()
          and cm.left_at is null
      )
  ) then
    raise exception 'Message not found or access denied';
  end if;

  insert into public.message_deletions(message_id, user_id)
  values (p_message_id, auth.uid())
  on conflict do nothing;
end;
$$;

create or replace function public.edit_message(
  p_message_id uuid,
  p_body text
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if length(trim(coalesce(p_body, ''))) = 0 or length(p_body) > 10000 then
    raise exception 'Message text is empty or too long';
  end if;

  update public.messages
  set body = p_body,
      edited_at = now()
  where id = p_message_id
    and sender_id = auth.uid()
    and kind = 'text'
    and deleted_for_everyone_at is null;

  if not found then
    raise exception 'Message not found or editing is not allowed';
  end if;
end;
$$;

create or replace function public.delete_message_for_everyone(p_message_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.messages
  set deleted_for_everyone_at = now()
  where id = p_message_id
    and sender_id = auth.uid()
    and deleted_for_everyone_at is null;

  if not found then
    raise exception 'Message not found or deletion is not allowed';
  end if;
end;
$$;

create or replace function public.apply_message_disappearing_timer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_seconds integer;
begin
  select c.disappearing_seconds into v_seconds
  from public.conversations c
  where c.id = new.conversation_id;

  if coalesce(v_seconds, 0) > 0 and new.expires_at is null then
    new.expires_at := now() + make_interval(secs => v_seconds);
  end if;
  return new;
end;
$$;

drop trigger if exists messages_apply_disappearing_timer on public.messages;
create trigger messages_apply_disappearing_timer
before insert on public.messages
for each row execute function public.apply_message_disappearing_timer();

grant execute on function public.set_disappearing_timer(uuid, integer) to authenticated;
grant execute on function public.hide_message_for_me(uuid) to authenticated;
grant execute on function public.edit_message(uuid, text) to authenticated;
grant execute on function public.delete_message_for_everyone(uuid) to authenticated;
