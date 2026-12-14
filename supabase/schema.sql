-- Bug Reporter: shared storage on Supabase (Postgres + Auth + Storage).
-- One database serves many projects: every bug belongs to a project, and only that project's members see it.
-- Safe to re-run.

create table if not exists public.projects (
  id         text primary key check (id ~ '^[a-z0-9-]{2,40}$'),
  name       text not null,
  prefix     text not null default 'BUG',
  modules    jsonb not null default '[]',
  links      jsonb not null default '[]',
  created_at timestamptz not null default now()
);

create table if not exists public.members (
  project_id text not null references public.projects(id) on delete cascade,
  email      text not null check (email = lower(email)),
  role       text not null default 'tester' check (role in ('tester','admin')),
  added_at   timestamptz not null default now(),
  primary key (project_id, email)
);

create table if not exists public.bugs (
  id             text primary key,
  project_id     text not null references public.projects(id) on delete cascade,
  no             int  not null,
  title          text not null check (length(title) between 1 and 200),
  module         text not null,
  platform       text,
  severity       text not null default 'medium' check (severity in ('critical','high','medium','low')),
  status         text not null default 'new' check (status in ('new','progress','reopened','retest','closed','notbug')),
  steps          text,
  expected       text,
  actual         text,
  build          text,
  login          text,
  shots          jsonb not null default '[]',
  reporter_id    uuid,
  reporter_email text,
  fixed_in       text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  log            jsonb not null default '[]',
  unique (project_id, no)
);
create index if not exists bugs_project_idx on public.bugs(project_id, updated_at desc);

-- who is calling: a signed-in tester (email from the login), or the owner's tools (SQL as postgres / service role)
create or replace function public.br_actor() returns text language sql stable as $$
  select coalesce(nullif(lower(auth.jwt()->>'email'),''), nullif(current_setting('br.by', true),''), 'claude')
$$;
create or replace function public.br_is_tool() returns boolean language sql stable as $$
  select auth.uid() is null and current_user in ('postgres','service_role','supabase_admin')
$$;
create or replace function public.br_role(p text) returns text language sql stable security definer set search_path = public as $$
  select m.role from public.members m
  join auth.users u on u.id = auth.uid() and u.email_confirmed_at is not null and lower(u.email) = m.email
  where m.project_id = p
$$;

-- every insert/update goes through here: numbers, authors, times and history are set by the database, never trusted from the browser
create or replace function public.br_bug_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare
  who text := public.br_actor();
  tool boolean := public.br_is_tool();
  my_role text := public.br_role(coalesce(new.project_id, old.project_id));
  added jsonb; e jsonb; out_log jsonb; content_changed boolean; status_logged boolean := false; note text;
begin
  if tg_op = 'INSERT' then
    perform pg_advisory_xact_lock(hashtext('br-no-' || new.project_id));
    select coalesce(max(no),0)+1 into new.no from public.bugs where project_id = new.project_id;
    new.reporter_id := auth.uid();
    new.reporter_email := who;
    -- keep an earlier creation time only when moving bugs saved in a browser (at most 90 days back)
    if new.created_at is null or new.created_at > now() or new.created_at < now() - interval '90 days' then new.created_at := now(); end if;
    if not tool then new.status := 'new'; end if;
    new.updated_at := now();
    new.fixed_in := case when tool then new.fixed_in else null end;
    new.log := jsonb_build_array(jsonb_build_object('at', new.created_at, 'by', who, 'type', 'created'));
    return new;
  end if;

  -- UPDATE: fixed fields stay fixed
  new.id := old.id; new.project_id := old.project_id; new.no := old.no;
  new.reporter_id := old.reporter_id; new.reporter_email := old.reporter_email; new.created_at := old.created_at;
  if not tool then new.fixed_in := old.fixed_in; end if;

  content_changed := (new.title, new.module, new.platform, new.severity, new.steps, new.expected, new.actual, new.build, new.login, new.shots)
                     is distinct from (old.title, old.module, old.platform, old.severity, old.steps, old.expected, old.actual, old.build, old.login, old.shots);
  if content_changed and not tool and old.reporter_id is distinct from auth.uid() and my_role is distinct from 'admin' then
    raise exception 'Only the reporter or an admin can edit this report' using errcode = '42501';
  end if;

  -- history: old entries kept as they were; entries the browser appended are re-stamped with the real author and time
  out_log := old.log;
  added := case when jsonb_typeof(new.log) = 'array' and jsonb_array_length(new.log) > jsonb_array_length(old.log)
                then (select coalesce(jsonb_agg(x order by i), '[]') from jsonb_array_elements(new.log) with ordinality t(x,i) where i > jsonb_array_length(old.log))
                else '[]' end;
  for e in select * from jsonb_array_elements(added) loop
    note := left(nullif(e->>'text',''), 4000);
    if e->>'type' = 'note' and note is not null then
      out_log := out_log || jsonb_build_object('at', now(), 'by', who, 'type', 'note', 'text', note);
    elsif e->>'type' = 'status' and new.status is distinct from old.status and not status_logged then
      out_log := out_log || jsonb_strip_nulls(jsonb_build_object('at', now(), 'by', who, 'type', 'status', 'from', old.status, 'to', new.status, 'text', note));
      status_logged := true;
    end if;
  end loop;
  if new.status is distinct from old.status and not status_logged then
    out_log := out_log || jsonb_build_object('at', now(), 'by', who, 'type', 'status', 'from', old.status, 'to', new.status);
  end if;
  if content_changed then out_log := out_log || jsonb_build_object('at', now(), 'by', who, 'type', 'edit'); end if;
  if new.fixed_in is distinct from old.fixed_in and new.fixed_in is not null then
    out_log := out_log || jsonb_build_object('at', now(), 'by', who, 'type', 'note', 'text', 'Fixed in ' || new.fixed_in);
  end if;
  new.log := out_log;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists br_bug_guard on public.bugs;
create trigger br_bug_guard before insert or update on public.bugs for each row execute function public.br_bug_guard();

-- row level security: members of a project only
alter table public.projects enable row level security;
alter table public.members  enable row level security;
alter table public.bugs     enable row level security;

drop policy if exists p_read on public.projects;
create policy p_read on public.projects for select to authenticated using (public.br_role(id) is not null);
drop policy if exists p_admin on public.projects;
create policy p_admin on public.projects for update to authenticated using (public.br_role(id) = 'admin') with check (public.br_role(id) = 'admin');

drop policy if exists m_read on public.members;
create policy m_read on public.members for select to authenticated using (public.br_role(project_id) is not null);

drop policy if exists b_read on public.bugs;
create policy b_read on public.bugs for select to authenticated using (public.br_role(project_id) is not null);
drop policy if exists b_add on public.bugs;
create policy b_add on public.bugs for insert to authenticated with check (public.br_role(project_id) is not null);
drop policy if exists b_change on public.bugs;
create policy b_change on public.bugs for update to authenticated using (public.br_role(project_id) is not null) with check (public.br_role(project_id) is not null);
drop policy if exists b_delete on public.bugs;
create policy b_delete on public.bugs for delete to authenticated using (public.br_role(project_id) = 'admin');

grant select, update on public.projects to authenticated;
grant select on public.members to authenticated;
grant select, insert, update, delete on public.bugs to authenticated;
revoke all on public.projects, public.members, public.bugs from anon;

-- live updates for open pages
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='bugs') then
    alter publication supabase_realtime add table public.bugs; end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='projects') then
    alter publication supabase_realtime add table public.projects; end if;
end $$;

-- screenshots: private bucket, path <project>/<file>; members of that project read and add, admins delete
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('shots', 'shots', false, 5242880, array['image/png','image/jpeg','image/gif','image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists shots_read on storage.objects;
create policy shots_read on storage.objects for select to authenticated
  using (bucket_id = 'shots' and public.br_role((storage.foldername(name))[1]) is not null);
drop policy if exists shots_add on storage.objects;
create policy shots_add on storage.objects for insert to authenticated
  with check (bucket_id = 'shots' and public.br_role((storage.foldername(name))[1]) is not null);
drop policy if exists shots_delete on storage.objects;
create policy shots_delete on storage.objects for delete to authenticated
  using (bucket_id = 'shots' and public.br_role((storage.foldername(name))[1]) = 'admin');
