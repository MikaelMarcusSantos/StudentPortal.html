create table if not exists public.consent_forms (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id) on delete cascade,
  student_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  event_date date,
  body text not null,
  status text not null default 'Pending'
    check (status in ('Pending', 'Approved', 'Declined')),
  teacher_id uuid references public.profiles(id) on delete set null,
  teacher_name text,
  signed_by text,
  decision_reason text,
  decided_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.consent_forms
  add column if not exists teacher_id uuid references public.profiles(id) on delete set null,
  add column if not exists teacher_name text,
  add column if not exists decision_reason text;

update public.consent_forms cf
set teacher_id = c.teacher_id
from public.classes c
where cf.class_id = c.id
  and cf.teacher_id is null
  and cf.event_date is not null
  and length(btrim(cf.title)) between 5 and 200
  and length(btrim(cf.body)) >= 20
  and (
    (cf.status = 'Pending' and cf.signed_by is null and cf.decision_reason is null and cf.decided_at is null)
    or (
      cf.status = 'Approved'
      and nullif(btrim(cf.signed_by), '') is not null
      and cf.decision_reason is null
      and cf.decided_at is not null
    )
    or (
      cf.status = 'Declined'
      and nullif(btrim(cf.signed_by), '') is not null
      and nullif(btrim(cf.decision_reason), '') is not null
      and cf.decided_at is not null
    )
  );

update public.consent_forms cf
set teacher_name = p.full_name
from public.profiles p
where cf.teacher_id = p.id
  and cf.teacher_name is null
  and cf.event_date is not null
  and length(btrim(cf.title)) between 5 and 200
  and length(btrim(cf.body)) >= 20
  and (
    (cf.status = 'Pending' and cf.signed_by is null and cf.decision_reason is null and cf.decided_at is null)
    or (
      cf.status = 'Approved'
      and nullif(btrim(cf.signed_by), '') is not null
      and cf.decision_reason is null
      and cf.decided_at is not null
    )
    or (
      cf.status = 'Declined'
      and nullif(btrim(cf.signed_by), '') is not null
      and nullif(btrim(cf.decision_reason), '') is not null
      and cf.decided_at is not null
    )
  );

alter table public.consent_forms
  drop constraint if exists consent_forms_title_check,
  drop constraint if exists consent_forms_body_check,
  drop constraint if exists consent_forms_decision_fields_check,
  drop constraint if exists consent_forms_title_length_check,
  drop constraint if exists consent_forms_body_length_check,
  drop constraint if exists consent_forms_event_date_required_check,
  drop constraint if exists consent_forms_decision_check;

alter table public.consent_forms
  add constraint consent_forms_title_length_check
    check (length(btrim(title)) between 5 and 200) not valid,
  add constraint consent_forms_body_length_check
    check (length(btrim(body)) >= 20) not valid,
  add constraint consent_forms_event_date_required_check
    check (event_date is not null) not valid,
  add constraint consent_forms_decision_check check (
    (status = 'Pending' and signed_by is null and decision_reason is null and decided_at is null)
    or (
      status = 'Approved'
      and nullif(btrim(signed_by), '') is not null
      and decision_reason is null
      and decided_at is not null
    )
    or (
      status = 'Declined'
      and nullif(btrim(signed_by), '') is not null
      and nullif(btrim(decision_reason), '') is not null
      and decided_at is not null
    )
  ) not valid;

create index if not exists consent_forms_class_created_idx
  on public.consent_forms (class_id, created_at desc);
create index if not exists consent_forms_student_created_idx
  on public.consent_forms (student_id, created_at desc);

create or replace function public.consent_teacher_assigned_class(p_class_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.classes c
    join public.profiles p on p.id = c.teacher_id
    where c.id = p_class_id
      and c.teacher_id = auth.uid()
      and p.role = 'teacher'
  );
$$;

create or replace function public.consent_student_in_class(
  p_class_id uuid,
  p_student_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.classes c
    join public.profiles p on p.section_id = c.section_id
    where c.id = p_class_id
      and p.id = p_student_id
      and p.role = 'student'
  );
$$;

create or replace function public.consent_parent_linked_to_student(p_student_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.parent_links pl
    join public.profiles p on p.id = pl.parent_id
    where pl.parent_id = auth.uid()
      and pl.student_id = p_student_id
      and p.role = 'parent'
  );
$$;

create or replace function public.consent_set_teacher()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.teacher_id := auth.uid();
  select p.full_name
    into new.teacher_name
    from public.profiles p
    where p.id = auth.uid()
      and p.role = 'teacher';

  if new.teacher_id is null or new.teacher_name is null then
    raise exception 'Only a signed-in teacher can send a consent form';
  end if;

  return new;
end;
$$;

create or replace function public.consent_validate_form()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (tg_op = 'INSERT' or new.title is distinct from old.title)
    and (length(btrim(new.title)) < 5 or length(btrim(new.title)) > 200) then
    raise exception 'Title must be between 5 and 200 characters';
  end if;
  if (tg_op = 'INSERT' or new.body is distinct from old.body)
    and length(btrim(new.body)) < 20 then
    raise exception 'Letter must be at least 20 characters';
  end if;
  if (tg_op = 'INSERT' or new.event_date is distinct from old.event_date)
    and (
      new.event_date is null
      or new.event_date <= current_date
      or new.event_date > (current_date + interval '5 years')::date
    ) then
    raise exception 'Event date must be after today and within five years';
  end if;
  return new;
end;
$$;

drop trigger if exists consent_forms_set_teacher on public.consent_forms;
create trigger consent_forms_set_teacher
  before insert on public.consent_forms
  for each row execute function public.consent_set_teacher();

drop trigger if exists consent_forms_validate on public.consent_forms;
create trigger consent_forms_validate
  before insert or update on public.consent_forms
  for each row execute function public.consent_validate_form();

revoke all on function public.consent_teacher_assigned_class(uuid) from public;
revoke all on function public.consent_student_in_class(uuid, uuid) from public;
revoke all on function public.consent_parent_linked_to_student(uuid) from public;
grant execute on function public.consent_teacher_assigned_class(uuid) to authenticated;
grant execute on function public.consent_student_in_class(uuid, uuid) to authenticated;
grant execute on function public.consent_parent_linked_to_student(uuid) to authenticated;

alter table public.consent_forms enable row level security;
revoke all on table public.consent_forms from anon, authenticated;
grant select on table public.consent_forms to authenticated;
grant insert (class_id, student_id, title, event_date, body, status)
  on public.consent_forms to authenticated;
grant update (title, event_date, body)
  on public.consent_forms to authenticated;
grant update (status, signed_by, decision_reason, decided_at)
  on public.consent_forms to authenticated;
grant delete on public.consent_forms to authenticated;

drop policy if exists consent_forms_select on public.consent_forms;
create policy consent_forms_select
  on public.consent_forms
  for select
  to authenticated
  using (
    student_id = auth.uid()
    or public.consent_parent_linked_to_student(student_id)
    or public.consent_teacher_assigned_class(class_id)
  );

drop policy if exists consent_forms_insert on public.consent_forms;
create policy consent_forms_insert
  on public.consent_forms
  for insert
  to authenticated
  with check (
    public.consent_teacher_assigned_class(class_id)
    and public.consent_student_in_class(class_id, student_id)
    and teacher_id = auth.uid()
    and status = 'Pending'
    and signed_by is null
    and decision_reason is null
    and decided_at is null
  );

drop policy if exists consent_forms_parent_decide on public.consent_forms;
create policy consent_forms_parent_decide
  on public.consent_forms
  for update
  to authenticated
  using (
    public.consent_parent_linked_to_student(student_id)
    and status = 'Pending'
    and event_date > current_date
  )
  with check (
    public.consent_parent_linked_to_student(student_id)
    and status in ('Approved', 'Declined')
    and event_date > current_date
    and nullif(btrim(signed_by), '') is not null
    and decided_at is not null
    and (
      (status = 'Approved' and decision_reason is null)
      or (status = 'Declined' and nullif(btrim(decision_reason), '') is not null)
    )
  );

drop policy if exists consent_forms_teacher_edit on public.consent_forms;
create policy consent_forms_teacher_edit
  on public.consent_forms
  for update
  to authenticated
  using (
    teacher_id = auth.uid()
    and status = 'Pending'
    and event_date > current_date
    and public.consent_teacher_assigned_class(class_id)
  )
  with check (
    teacher_id = auth.uid()
    and status = 'Pending'
    and event_date > current_date
    and public.consent_teacher_assigned_class(class_id)
  );

drop policy if exists consent_forms_teacher_delete on public.consent_forms;
create policy consent_forms_teacher_delete
  on public.consent_forms
  for delete
  to authenticated
  using (
    teacher_id = auth.uid()
    and status = 'Pending'
    and event_date > current_date
    and public.consent_teacher_assigned_class(class_id)
  );
