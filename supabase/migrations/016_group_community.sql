-- Member-only community data. All access goes through authenticated RPCs.
create table public.group_members (
 group_id uuid not null references public.group_listings(id) on delete cascade,
 profile_id uuid not null references public.profiles(id) on delete cascade,
 sequence bigint generated always as identity unique,
 joined_at timestamptz not null default clock_timestamp(),
 primary key(group_id,profile_id)
);
create table public.group_messages (
 id uuid primary key default gen_random_uuid(),
 group_id uuid not null references public.group_listings(id) on delete cascade,
 sender_id uuid references public.profiles(id) on delete set null,
 client_id uuid not null,
 sequence bigint generated always as identity unique,
 body text not null check(char_length(body) between 1 and 4000 and body ~ '[^[:space:]]'),
 kind text not null default 'message' check(kind in ('message','event')),
 created_at timestamptz not null default clock_timestamp(),
 unique(group_id,sender_id,client_id)
);
create table public.group_events (
 id uuid primary key,
 group_id uuid not null references public.group_listings(id) on delete cascade,
 sequence bigint generated always as identity unique,
 title text not null check(char_length(title) between 1 and 120),
 description text not null default '' check(char_length(description)<=2000),
 starts_at timestamptz not null,
 time_zone text not null,
 place jsonb not null,
 status text not null default 'scheduled' check(status in ('scheduled','cancelled')),
 version bigint not null default 1,
 created_by uuid references public.profiles(id) on delete set null,
 creation_request_id uuid not null,
 creation_payload jsonb not null,
 last_request_id uuid not null,
 last_payload jsonb not null,
 unique(id,group_id)
);
alter table public.group_messages add column event_id uuid references public.group_events(id) on delete set null;
create table public.group_event_responses (
 event_id uuid not null,
 group_id uuid not null,
 profile_id uuid not null,
 event_version bigint not null,
 going boolean not null,
 primary key(event_id,profile_id),
 foreign key(event_id,group_id) references public.group_events(id,group_id) on delete cascade,
 foreign key(group_id,profile_id) references public.group_members(group_id,profile_id) on delete cascade
);
create index group_members_profile on public.group_members(profile_id,group_id);
create index group_messages_history on public.group_messages(group_id,sequence desc);
create index group_events_history on public.group_events(group_id,sequence desc);
alter table public.group_members enable row level security;
alter table public.group_messages enable row level security;
alter table public.group_events enable row level security;
alter table public.group_event_responses enable row level security;
revoke all on public.group_members,public.group_messages,public.group_events,public.group_event_responses from public,anon,authenticated,service_role;
revoke all on sequence public.group_members_sequence_seq,public.group_messages_sequence_seq,public.group_events_sequence_seq from public,anon,authenticated,service_role;

create function group_private.actor() returns uuid language plpgsql stable set search_path='' as $$
declare actor uuid;
begin
 select p.id into actor from public.profiles p join auth.users u on u.id=p.owner_id
 where p.owner_id=auth.uid() and u.deleted_at is null and (u.banned_until is null or u.banned_until<=now());
 if actor is null then raise insufficient_privilege using message='A live signed-in profile is required'; end if;
 return actor;
end; $$;
create function group_private.is_organizer(p_group_id uuid,p_profile_id uuid) returns boolean
language sql stable set search_path='' as $$
 select coalesce((select g.creator_id=p.owner_id or (g.creator_id is null and g.contact_id=p.id)
 from public.group_listings g join public.profiles p on p.id=p_profile_id where g.id=p_group_id),false);
$$;
create function group_private.require_member(p_group_id uuid) returns uuid language plpgsql set search_path='' as $$
declare actor uuid:=group_private.actor();
begin
 -- All community operations lock the group before membership/event rows.
 perform 1 from public.group_listings where id=p_group_id for share;
 if not found then raise insufficient_privilege using message='Group no longer exists'; end if;
 perform 1 from public.group_members where group_id=p_group_id and profile_id=actor for share;
 if not found then raise insufficient_privilege using message='Join this group to access members, chat and events'; end if;
 return actor;
end; $$;
create function group_private.require_organizer(p_group_id uuid) returns uuid language plpgsql set search_path='' as $$
declare actor uuid:=group_private.require_member(p_group_id);
begin
 perform 1 from public.group_listings where id=p_group_id for share;
 if not group_private.is_organizer(p_group_id,actor) then raise insufficient_privilege using message='Only the organizer can manage events'; end if;
 return actor;
end; $$;
create function group_private.add_organizer_member() returns trigger language plpgsql set search_path='' as $$
begin
 insert into public.group_members(group_id,profile_id)
 select new.id,p.id from public.profiles p
 where (new.creator_id is not null and p.owner_id=new.creator_id) or (new.creator_id is null and p.id=new.contact_id)
 on conflict do nothing;
 return new;
end; $$;
create trigger group_organizer_membership after insert or update of contact_id,creator_id on public.group_listings
 for each row execute function group_private.add_organizer_member();
insert into public.group_members(group_id,profile_id)
 select g.id,p.id from public.group_listings g join public.profiles p
 on (g.creator_id is not null and p.owner_id=g.creator_id) or (g.creator_id is null and p.id=g.contact_id)
 on conflict do nothing;

-- Preserve the original public function identity for existing callers.
create function group_private.listing_base(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 if auth.uid() is null then raise insufficient_privilege using message='Authentication required'; end if;
 select jsonb_build_object('id',g.id,'name',g.name,'area_name',g.area_name,'description',g.description,
 'contact',group_private.live_player(g.contact_id),
 'introduction',case when g.introduction_text is not null and group_private.live_player(g.introduction_profile_id) is not null then
 jsonb_build_object('text',g.introduction_text,'player',group_private.live_player(g.introduction_profile_id)) else null end,
 'can_manage',coalesce(g.creator_id=auth.uid(),false),'version',g.version,
 'area',case when g.creator_id=auth.uid() then jsonb_build_object('name',g.area_name,'latitude',g.latitude,'longitude',g.longitude,'country_code','US') else null end)
 into result from public.group_listings g where g.id=p_id;
 return result;
end; $$;
create or replace function public.get_group_listing(p_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; actor uuid;
begin
 result:=group_private.listing_base(p_id);
 if result is null then return null; end if;
 select id into actor from public.profiles where owner_id=auth.uid();
 return result||jsonb_build_object(
 'is_member',exists(select 1 from public.group_members where group_id=p_id and profile_id=actor),
 'is_organizer',group_private.is_organizer(p_id,actor),
 'member_count',(select count(*) from public.group_members m where m.group_id=p_id and group_private.live_player(m.profile_id) is not null));
end; $$;
revoke all on function public.get_group_listing(uuid) from public,anon;
grant execute on function public.get_group_listing(uuid) to authenticated;
-- Existing PL/pgSQL readers resolve get_group_listing by name on their next call.
create or replace function public.list_my_groups() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise insufficient_privilege using message='Authentication required'; end if;
 return coalesce((select jsonb_agg(public.get_group_listing(g.id) order by g.updated_at desc,g.id)
 from public.group_listings g where g.creator_id=auth.uid() or exists(
  select 1 from public.group_members m join public.profiles p on p.id=m.profile_id where m.group_id=g.id and p.owner_id=auth.uid())), '[]'::jsonb);
end; $$;
create function public.set_group_membership(p_group_id uuid,p_join boolean) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=group_private.actor();
begin
 if p_join is null then raise exception using errcode='22023',message='Choose join or leave'; end if;
 perform 1 from public.group_listings where id=p_group_id for update;
 if not found then raise exception using errcode='PT409',message='Group no longer exists'; end if;
 if p_join then insert into public.group_members(group_id,profile_id) values(p_group_id,actor) on conflict do nothing;
 else
  if group_private.is_organizer(p_group_id,actor) then raise exception using errcode='22023',message='The organizer must remain a member'; end if;
  delete from public.group_members where group_id=p_group_id and profile_id=actor;
 end if;
 return public.get_group_listing(p_group_id);
end; $$;
create function public.list_group_members(p_group_id uuid,p_after bigint default null,p_limit integer default 50)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform group_private.require_member(p_group_id);
 if p_limit is null or p_limit not between 1 and 100 or (p_after is not null and p_after<0) then raise exception using errcode='22023',message='Invalid page'; end if;
 return (with page as (
  select m.* from public.group_members m where m.group_id=p_group_id and (p_after is null or m.sequence>p_after)
  and group_private.live_player(m.profile_id) is not null order by m.sequence limit p_limit+1
 ), shown as (select * from page order by sequence limit p_limit)
 select jsonb_build_object('members',coalesce((select jsonb_agg(group_private.live_player(s.profile_id)||jsonb_build_object('sequence',s.sequence,'joined_at',s.joined_at,'is_organizer',group_private.is_organizer(p_group_id,s.profile_id)) order by s.sequence) from shown s),'[]'::jsonb),
 'next_cursor',case when (select count(*) from page)>p_limit then (select max(sequence) from shown) else null end));
end; $$;
create function group_private.message_document(p_id uuid,p_actor uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',m.id,'group_id',m.group_id,'sender',group_private.live_player(m.sender_id),'is_mine',coalesce(m.sender_id=p_actor,false),'client_id',m.client_id,
 'sequence',m.sequence,'body',m.body,'created_at',m.created_at,'event_id',m.event_id) from public.group_messages m where m.id=p_id;
$$;
create function public.group_message_history(p_group_id uuid,p_before bigint default null,p_limit integer default 50)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=group_private.require_member(p_group_id);
begin
 if p_limit is null or p_limit not between 1 and 100 or (p_before is not null and p_before<0) then raise exception using errcode='22023',message='Invalid page'; end if;
 return (with page as (select * from public.group_messages where group_id=p_group_id and (p_before is null or sequence<p_before) order by sequence desc limit p_limit+1),
 shown as (select * from page order by sequence desc limit p_limit)
 select jsonb_build_object('messages',coalesce((select jsonb_agg(group_private.message_document(s.id,actor) order by s.sequence) from shown s),'[]'::jsonb),
 'next_cursor',case when (select count(*) from page)>p_limit then (select min(sequence) from shown) else null end));
end; $$;
create function public.send_group_message(p_group_id uuid,p_client_id uuid,p_body text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=group_private.require_member(p_group_id); saved public.group_messages; body text:=btrim(p_body,E' \t\r\n');
begin
 if p_client_id is null or body is null or char_length(body) not between 1 and 4000 or body !~ '[^[:space:]]'
 or regexp_replace(body,E'[\n\r\t]','','g') ~ '[[:cntrl:]]' then raise exception using errcode='22023',message='Enter a message of 1–4000 characters'; end if;
 insert into public.group_messages(group_id,sender_id,client_id,body) values(p_group_id,actor,p_client_id,body)
 on conflict(group_id,sender_id,client_id) do nothing;
 select * into saved from public.group_messages where group_id=p_group_id and sender_id=actor and client_id=p_client_id;
 if saved.body<>body or saved.kind<>'message' then raise exception using errcode='22023',message='Message retry details changed'; end if;
 return group_private.message_document(saved.id,actor);
end; $$;

create function group_private.event_document(p_id uuid,p_actor uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('id',e.id,'group_id',e.group_id,'sequence',e.sequence,'title',e.title,'description',e.description,
 'starts_at',e.starts_at,'time_zone',e.time_zone,'place',e.place,'status',e.status,'version',e.version,
 'created_by',group_private.live_player(e.created_by),'can_manage',group_private.is_organizer(e.group_id,p_actor) and e.status='scheduled' and e.starts_at>now(),
 'my_response',(select r.going from public.group_event_responses r where r.event_id=e.id and r.profile_id=p_actor and r.event_version=e.version),
 'going_count',(select count(*) from public.group_event_responses r where r.event_id=e.id and r.event_version=e.version and r.going and group_private.live_player(r.profile_id) is not null),
 'attendees',coalesce((select jsonb_agg(group_private.live_player(r.profile_id) order by p.display_name,r.profile_id) from public.group_event_responses r join public.profiles p on p.id=r.profile_id
 where r.event_id=e.id and r.event_version=e.version and r.going and group_private.live_player(r.profile_id) is not null),'[]'::jsonb))
 from public.group_events e where e.id=p_id;
$$;
create function public.get_group_event(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare group_id uuid; actor uuid;
begin
 select e.group_id into group_id from public.group_events e where e.id=p_id;
 if group_id is null then raise exception using errcode='PT404',message='Event no longer exists'; end if;
 actor:=group_private.require_member(group_id);
 return group_private.event_document(p_id,actor);
end; $$;
create function public.list_group_events(p_group_id uuid,p_before bigint default null,p_limit integer default 50)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=group_private.require_member(p_group_id);
begin
 if p_limit is null or p_limit not between 1 and 100 or (p_before is not null and p_before<0) then raise exception using errcode='22023',message='Invalid page'; end if;
 return (with page as (select * from public.group_events where group_id=p_group_id and (p_before is null or sequence<p_before) order by sequence desc limit p_limit+1),
 shown as (select * from page order by sequence desc limit p_limit)
 select jsonb_build_object('events',coalesce((select jsonb_agg(group_private.event_document(s.id,actor) order by s.starts_at,s.id) from shown s),'[]'::jsonb),
 'next_cursor',case when (select count(*) from page)>p_limit then (select min(sequence) from shown) else null end));
end; $$;
create function public.save_group_event(p_id uuid,p_group_id uuid,p_request_id uuid,p_expected_version bigint,
 p_title text,p_description text,p_starts_at timestamptz,p_time_zone text,p_place jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=group_private.require_organizer(p_group_id); existing public.group_events;
 title text:=btrim(p_title); details text:=btrim(coalesce(p_description,''),E' \t\r\n'); payload jsonb; created boolean:=false;
begin
 if p_id is null or p_request_id is null or title is null or char_length(title) not between 1 and 120 or title ~ '[[:cntrl:]]'
 or char_length(details)>2000 or regexp_replace(details,E'[\n\r\t]','','g') ~ '[[:cntrl:]]'
 or p_starts_at is null or not isfinite(p_starts_at) or p_time_zone is null or not exists(select 1 from pg_catalog.pg_timezone_names where name=p_time_zone)
 then raise exception using errcode='22023',message='Invalid event details'; end if;
 perform public.validate_meeting_place(p_place);
 payload:=jsonb_build_object('title',title,'description',details,'starts_at',p_starts_at,'time_zone',p_time_zone,'place',p_place);
 if p_expected_version is null then
  -- Serialize creation with this event identity before checking for an existing retry.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_id::text,0));
 end if;
 select * into existing from public.group_events where id=p_id for update;
 if found then
  if existing.group_id<>p_group_id then raise insufficient_privilege using message='Event belongs to another group'; end if;
  if p_expected_version is null then
   if existing.creation_request_id<>p_request_id or existing.creation_payload is distinct from payload then raise exception using errcode='PT409',message='Creation details changed'; end if;
   return group_private.event_document(p_id,actor);
  end if;
  if existing.last_request_id=p_request_id then
   if existing.last_payload is distinct from payload then raise exception using errcode='22023',message='Retry details changed'; end if;
   return group_private.event_document(p_id,actor);
  end if;
  if existing.version<>p_expected_version or existing.status<>'scheduled' then raise exception using errcode='PT409',message='Event changed; review latest details'; end if;
 else
  if p_expected_version is not null then raise exception using errcode='PT409',message='Event no longer exists'; end if;
  created:=true;
 end if;
 if p_starts_at<=clock_timestamp() then raise exception using errcode='22023',message='Choose a future event time'; end if;
 if created then
  insert into public.group_events(id,group_id,title,description,starts_at,time_zone,place,created_by,creation_request_id,creation_payload,last_request_id,last_payload)
  values(p_id,p_group_id,title,details,p_starts_at,p_time_zone,p_place,actor,p_request_id,payload,p_request_id,payload);
 else
  update public.group_events set title=payload->>'title',description=details,starts_at=p_starts_at,time_zone=p_time_zone,place=p_place,
  version=version+1,last_request_id=p_request_id,last_payload=payload where id=p_id;
 end if;
 insert into public.group_messages(group_id,sender_id,client_id,body,kind,event_id)
 values(p_group_id,actor,gen_random_uuid(),case when created then 'Event created: ' else 'Event updated: ' end||title,'event',p_id);
 return group_private.event_document(p_id,actor);
end; $$;
create function public.respond_group_event(p_id uuid,p_expected_version bigint,p_going boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare existing public.group_events; actor uuid; event_group uuid;
begin
 select group_id into event_group from public.group_events where id=p_id;
 if event_group is null then raise exception using errcode='PT404',message='Event no longer exists'; end if;
 actor:=group_private.require_member(event_group);
 select * into existing from public.group_events where id=p_id for share;
 if not found then raise exception using errcode='PT404',message='Event no longer exists'; end if;
 if p_expected_version is null or existing.version<>p_expected_version or existing.status<>'scheduled' or existing.starts_at<=clock_timestamp()
 then raise exception using errcode='PT409',message='Event changed or has ended'; end if;
 if p_going is null then raise exception using errcode='22023',message='Choose Going or Not going'; end if;
 insert into public.group_event_responses(event_id,group_id,profile_id,event_version,going)
 values(p_id,existing.group_id,actor,existing.version,p_going)
 on conflict(event_id,profile_id) do update set event_version=excluded.event_version,going=excluded.going;
 return group_private.event_document(p_id,actor);
end; $$;
create function public.cancel_group_event(p_id uuid,p_expected_version bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare existing public.group_events; actor uuid; event_group uuid;
begin
 select group_id into event_group from public.group_events where id=p_id;
 if event_group is null then raise exception using errcode='PT404',message='Event no longer exists'; end if;
 actor:=group_private.require_organizer(event_group);
 select * into existing from public.group_events where id=p_id for update;
 if not found then raise exception using errcode='PT404',message='Event no longer exists'; end if;
 if existing.status='cancelled' then return group_private.event_document(p_id,actor); end if;
 if p_expected_version is null or existing.version<>p_expected_version or existing.starts_at<=clock_timestamp()
 then raise exception using errcode='PT409',message='Event changed or has ended'; end if;
 update public.group_events set status='cancelled',version=version+1 where id=p_id;
 insert into public.group_messages(group_id,sender_id,client_id,body,kind,event_id)
 values(existing.group_id,actor,gen_random_uuid(),'Event cancelled: '||existing.title,'event',p_id);
 return group_private.event_document(p_id,actor);
end; $$;
revoke all on all functions in schema group_private from public,anon,authenticated,service_role;
revoke all on function public.set_group_membership(uuid,boolean),public.list_group_members(uuid,bigint,integer),public.group_message_history(uuid,bigint,integer),
 public.send_group_message(uuid,uuid,text),public.get_group_event(uuid),public.list_group_events(uuid,bigint,integer),
 public.save_group_event(uuid,uuid,uuid,bigint,text,text,timestamptz,text,jsonb),public.respond_group_event(uuid,bigint,boolean),public.cancel_group_event(uuid,bigint) from public,anon;
grant execute on function public.set_group_membership(uuid,boolean),public.list_group_members(uuid,bigint,integer),public.group_message_history(uuid,bigint,integer),
 public.send_group_message(uuid,uuid,text),public.get_group_event(uuid),public.list_group_events(uuid,bigint,integer),
 public.save_group_event(uuid,uuid,uuid,bigint,text,text,timestamptz,text,jsonb),public.respond_group_event(uuid,bigint,boolean),public.cancel_group_event(uuid,bigint) to authenticated;
notify pgrst, 'reload schema';
