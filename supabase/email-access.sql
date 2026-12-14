-- Bug Reporter: email-only access for testers and AI agents (no password).
-- People and agents identify themselves with an email. The email must be on the project's allowed domains or in members.
-- All access goes through these functions (callable with the public key); the tables themselves stay closed to anonymous users.
-- Admin work (delete, project set-up) still needs a password login. Safe to re-run.

alter table public.projects add column if not exists allowed_domains text[] not null default '{}';

-- the trigger treats calls from these functions as the person named by br.by, not as the owner's tools
create or replace function public.br_is_tool() returns boolean language sql stable as $$
  select auth.uid() is null and current_user in ('postgres','service_role','supabase_admin')
         and coalesce(current_setting('br.via', true),'') <> 'email'
$$;

create or replace function public.br_email_ok(p text, e text) returns boolean language sql stable security definer set search_path = public as $$
  select e ~ '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$'
     and exists (select 1 from projects where id = p
                 and (split_part(e,'@',2) = any(allowed_domains)
                      or exists (select 1 from members m where m.project_id = p and m.email = e)))
$$;

create or replace function public.br_enter(p text, e text) returns text language plpgsql security definer set search_path = public as $$
declare em text := lower(trim(coalesce(e,'')));
begin
  if not br_email_ok(p, em) then
    raise exception 'This email is not allowed on project %. Use your company email, or ask the owner to add you.', p using errcode = '42501';
  end if;
  perform set_config('br.by', em, true);
  perform set_config('br.via', 'email', true);
  return em;
end $$;

-- project set-up (name, prefix, modules, links)
create or replace function public.br_project(p_project text, p_email text) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform br_enter(p_project, p_email);
  return (select jsonb_build_object('id',id,'name',name,'prefix',prefix,'modules',modules,'links',links) from projects where id = p_project);
end $$;

-- all bugs of a project (optionally only those changed since a time)
create or replace function public.br_bugs(p_project text, p_email text, p_since timestamptz default null) returns setof public.bugs
language plpgsql security definer set search_path = public as $$
begin
  perform br_enter(p_project, p_email);
  return query select * from bugs where project_id = p_project and (p_since is null or updated_at > p_since) order by no;
end $$;

-- report a bug. Required: title, module, steps, actual. severity: critical|high|medium|low (default medium)
create or replace function public.br_report(p_project text, p_email text, p_title text, p_module text, p_steps text, p_actual text,
  p_expected text default null, p_severity text default 'medium', p_platform text default null, p_build text default null,
  p_login text default null, p_shots jsonb default '[]', p_created_at timestamptz default null, p_id text default null)
returns public.bugs language plpgsql security definer set search_path = public as $$
declare r bugs;
begin
  perform br_enter(p_project, p_email);
  if coalesce(trim(p_title),'') = '' or coalesce(trim(p_module),'') = '' or coalesce(trim(p_steps),'') = '' or coalesce(trim(p_actual),'') = '' then
    raise exception 'title, module, steps and actual are required' using errcode = '22023';
  end if;
  if p_login ~* 'pass(word)?\s*[:=]' then raise exception 'Leave passwords out of the report' using errcode = '22023'; end if;
  insert into bugs(id, project_id, title, module, platform, severity, steps, expected, actual, build, login, shots, created_at)
  values (coalesce(nullif(p_id,''), 'b' || replace(gen_random_uuid()::text,'-','')), p_project, left(p_title,200), left(p_module,120), left(p_platform,60),
          case when p_severity in ('critical','high','medium','low') then p_severity else 'medium' end,
          left(p_steps,20000), left(p_expected,8000), left(p_actual,8000), left(p_build,120), left(p_login,120),
          case when jsonb_typeof(p_shots) = 'array' then p_shots else '[]' end, p_created_at)
  returning * into r;
  return r;
end $$;

-- change status, with an optional note. status: new|progress|reopened|retest|closed|notbug
create or replace function public.br_status(p_project text, p_email text, p_no int, p_status text, p_note text default null)
returns public.bugs language plpgsql security definer set search_path = public as $$
declare r bugs;
begin
  perform br_enter(p_project, p_email);
  update bugs set status = p_status,
         log = log || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('type','status','text',nullif(trim(coalesce(p_note,'')),''))))
   where project_id = p_project and no = p_no returning * into r;
  if r.id is null then raise exception 'No bug % in %', p_no, p_project using errcode = 'P0002'; end if;
  return r;
end $$;

create or replace function public.br_note(p_project text, p_email text, p_no int, p_note text)
returns public.bugs language plpgsql security definer set search_path = public as $$
declare r bugs;
begin
  perform br_enter(p_project, p_email);
  if coalesce(trim(p_note),'') = '' then raise exception 'note is empty' using errcode = '22023'; end if;
  update bugs set log = log || jsonb_build_array(jsonb_build_object('type','note','text',p_note))
   where project_id = p_project and no = p_no returning * into r;
  if r.id is null then raise exception 'No bug % in %', p_no, p_project using errcode = 'P0002'; end if;
  return r;
end $$;

-- edit the report itself: only the person who reported it (same email)
create or replace function public.br_edit(p_project text, p_email text, p_no int, p_fields jsonb)
returns public.bugs language plpgsql security definer set search_path = public as $$
declare em text; r bugs; f jsonb := coalesce(p_fields,'{}');
begin
  em := br_enter(p_project, p_email);
  select * into r from bugs where project_id = p_project and no = p_no;
  if r.id is null then raise exception 'No bug % in %', p_no, p_project using errcode = 'P0002'; end if;
  if r.reporter_email is distinct from em then raise exception 'Only the person who reported this bug can edit it' using errcode = '42501'; end if;
  update bugs set
    title    = coalesce(left(f->>'title',200), title),
    module   = coalesce(left(f->>'module',120), module),
    platform = coalesce(left(f->>'platform',60), platform),
    severity = case when f->>'severity' in ('critical','high','medium','low') then f->>'severity' else severity end,
    steps    = coalesce(left(f->>'steps',20000), steps),
    expected = coalesce(left(f->>'expected',8000), expected),
    actual   = coalesce(left(f->>'actual',8000), actual),
    build    = coalesce(left(f->>'build',120), build),
    login    = coalesce(left(f->>'login',120), login),
    shots    = case when jsonb_typeof(f->'shots') = 'array' then f->'shots' else shots end
  where id = r.id returning * into r;
  return r;
end $$;

-- who may call what
revoke all on function public.br_enter(text,text), public.br_email_ok(text,text) from public, anon, authenticated;
grant execute on function public.br_project(text,text), public.br_bugs(text,text,timestamptz),
  public.br_report(text,text,text,text,text,text,text,text,text,text,text,jsonb,timestamptz,text),
  public.br_status(text,text,int,text,text), public.br_note(text,text,int,text), public.br_edit(text,text,int,jsonb)
  to anon, authenticated;

-- screenshots: anyone using the page can add an image under <project>/
create or replace function public.br_project_exists(p text) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from projects where id = p)
$$;
grant execute on function public.br_project_exists(text) to anon, authenticated;
drop policy if exists shots_add_email on storage.objects;
create policy shots_add_email on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'shots' and public.br_project_exists((storage.foldername(name))[1]));
-- images are served by their exact (random) address only; nobody can list the folder
drop policy if exists shots_read_email on storage.objects;
update storage.buckets set public = true where id = 'shots';

update public.projects set allowed_domains = array['winitsoftware.com'] where id = 'alokozay' and allowed_domains = '{}';
