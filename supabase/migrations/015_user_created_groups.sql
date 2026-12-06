-- Users own listings they create; operator listings remain read-only to clients.
alter table public.group_listings
 add column creator_id uuid references auth.users(id) on delete cascade,
 add column version bigint not null default 1 check (version > 0),
 add column creation_request_id uuid,
 add column creation_payload jsonb,
 add column last_request_id uuid,
 add column last_payload jsonb;
create index group_listings_creator on public.group_listings(creator_id) where creator_id is not null;
alter table public.group_listings drop constraint group_listings_description_check;
alter table public.group_listings add constraint group_listings_description_check check (
 char_length(description) between 1 and 2000 and regexp_replace(description,E'[\n\r\t]','','g') !~ '[[:cntrl:]]');

create or replace function public.get_group_listing(p_id uuid) returns jsonb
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

create function public.save_user_group(p_id uuid,p_request_id uuid,p_expected_version bigint,
 p_name text,p_description text,p_area_name text,p_latitude double precision,p_longitude double precision,p_country_code text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); contact uuid; existing public.group_listings; payload jsonb; normalized_description text;
begin
 if actor is null then raise insufficient_privilege using message='Authentication required'; end if;
 select p.id into contact from public.profiles p join auth.users u on u.id=p.owner_id
 where p.owner_id=actor and u.deleted_at is null and (u.banned_until is null or u.banned_until<=now());
 if contact is null then raise insufficient_privilege using message='A live profile is required'; end if;
 if p_id is null or p_request_id is null or p_name is null or char_length(btrim(p_name)) not between 1 and 120 or p_name ~ '[[:cntrl:]]'
 then raise exception using errcode='22023',message='Enter a group name of 1–120 characters'; end if;
 normalized_description:=btrim(replace(p_description,E'\r\n',E'\n'));
 if normalized_description is null or char_length(normalized_description) not between 1 and 2000 or normalized_description !~ '[^[:space:]]' or regexp_replace(normalized_description,E'[\n\r\t]','','g') ~ '[[:cntrl:]]'
 then raise exception using errcode='22023',message='Enter a description of 1–2000 characters'; end if;
 perform public.validate_area(p_area_name,p_latitude,p_longitude,p_country_code,5);
 payload:=jsonb_build_object('name',btrim(p_name),'description',normalized_description,'area_name',btrim(p_area_name),
  'latitude',round(p_latitude::numeric,2),'longitude',round(p_longitude::numeric,2));
 -- Lock before inspecting identity/version; INSERT conflicts serialize concurrent creation retries.
 if p_expected_version is null then
  insert into public.group_listings(id,name,area_name,latitude,longitude,description,contact_id,creator_id,creation_request_id,creation_payload,last_request_id,last_payload)
  values(p_id,payload->>'name',payload->>'area_name',(payload->>'latitude')::numeric,(payload->>'longitude')::numeric,
   normalized_description,contact,actor,p_request_id,payload,p_request_id,payload)
  on conflict(id) do nothing;
 end if;
 select * into existing from public.group_listings where id=p_id for update;
 if not found then raise exception using errcode='PT409',message='This group no longer exists'; end if;
 if existing.creator_id is distinct from actor then raise insufficient_privilege using message='Only the creator can edit this group'; end if;
 if p_expected_version is null then
  if existing.creation_request_id is distinct from p_request_id or existing.creation_payload is distinct from payload
  then raise exception using errcode='PT409',message='Creation request does not match'; end if;
  return public.get_group_listing(p_id);
 end if;
 if existing.last_request_id=p_request_id then
  if existing.last_payload is distinct from payload then raise exception using errcode='22023',message='Request details changed'; end if;
  return public.get_group_listing(p_id);
 end if;
 if existing.version<>p_expected_version then raise exception using errcode='PT409',message='Group details have changed'; end if;
 update public.group_listings set name=payload->>'name',description=normalized_description,area_name=payload->>'area_name',
  latitude=(payload->>'latitude')::numeric,longitude=(payload->>'longitude')::numeric,contact_id=contact,
  version=version+1,updated_at=now(),last_request_id=p_request_id,last_payload=payload where id=p_id;
 return public.get_group_listing(p_id);
end; $$;

create function public.list_my_groups() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise insufficient_privilege using message='Authentication required'; end if;
 return coalesce((select jsonb_agg(public.get_group_listing(g.id) order by g.updated_at desc,g.id)
  from public.group_listings g where g.creator_id=auth.uid()),'[]'::jsonb);
end; $$;

create function public.remove_user_group(p_id uuid,p_expected_version bigint) returns void
language plpgsql security definer set search_path='' as $$
declare existing public.group_listings;
begin
 if auth.uid() is null then raise insufficient_privilege using message='Authentication required'; end if;
 select * into existing from public.group_listings where id=p_id for update;
 if not found then return; end if;
 if existing.creator_id is distinct from auth.uid() then raise insufficient_privilege using message='Only the creator can remove this group'; end if;
 if p_expected_version is null or existing.version<>p_expected_version then raise exception using errcode='PT409',message='Group details have changed'; end if;
 delete from public.group_listings where id=p_id;
end; $$;
revoke all on function public.save_user_group(uuid,uuid,bigint,text,text,text,double precision,double precision,text),public.list_my_groups(),public.remove_user_group(uuid,bigint) from public,anon;
grant execute on function public.save_user_group(uuid,uuid,bigint,text,text,text,double precision,double precision,text),public.list_my_groups(),public.remove_user_group(uuid,bigint) to authenticated;

-- Operator updates also invalidate open user editors.
create function group_private.advance_listing_version() returns trigger language plpgsql set search_path='' as $$
begin new.version:=old.version+1; return new; end; $$;
revoke all on function group_private.advance_listing_version() from public,anon,authenticated,service_role;
create trigger group_listing_version before update on public.group_listings
 for each row execute function group_private.advance_listing_version();

notify pgrst, 'reload schema';
