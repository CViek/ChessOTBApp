begin;
create extension if not exists pgtap with schema extensions;
select plan(27);
insert into auth.users(id,email) values
 ('95111111-1111-1111-1111-111111111111','group-owner@example.test'),
 ('95222222-2222-2222-2222-222222222222','group-reader@example.test');
insert into public.profiles(id,owner_id,display_name) values
 ('95aaaaaa-1111-1111-1111-111111111111','95111111-1111-1111-1111-111111111111','Group owner'),
 ('95bbbbbb-2222-2222-2222-222222222222','95222222-2222-2222-2222-222222222222','Group reader');
set local role authenticated;
select set_config('request.jwt.claim.sub','95111111-1111-1111-1111-111111111111',true);
select lives_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000001','95000000-0000-0000-0000-000000000101',null,' Campus Chess ',E'Casual games\nAll levels welcome.','New York, NY',40.71283,-74.00605,'US')$$,'user creates a group');
select is(public.get_group_listing('95000000-0000-0000-0000-000000000001')->>'name','Campus Chess','name trimmed');
select is(public.get_group_listing('95000000-0000-0000-0000-000000000001')->'contact'->>'id','95aaaaaa-1111-1111-1111-111111111111','creator is designated contact');
select is(public.get_group_listing('95000000-0000-0000-0000-000000000001')->>'can_manage','true','owner can manage');
select is(public.get_group_listing('95000000-0000-0000-0000-000000000001')->'area'->>'latitude','40.71','only approximate area saved');
select is(jsonb_array_length(public.list_my_groups()),1,'owned groups independent of radius');
select lives_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000001','95000000-0000-0000-0000-000000000101',null,'Campus Chess',E'Casual games\nAll levels welcome.','New York, NY',40.71,-74.01,'US')$$,'creation retry succeeds');
select is((public.get_group_listing('95000000-0000-0000-0000-000000000001')->>'version')::integer,1,'retry does not duplicate or increment version');
select lives_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000001','95000000-0000-0000-0000-000000000102',1,'Campus Chess Club','Weekly casual games','Boston, MA',42.36,-71.06,'US')$$,'owner edits name description and area');
select lives_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000001','95000000-0000-0000-0000-000000000102',1,'Campus Chess Club','Weekly casual games','Boston, MA',42.36,-71.06,'US')$$,'edit retry is idempotent');
select is((public.get_group_listing('95000000-0000-0000-0000-000000000001')->>'version')::integer,2,'one version increment');
select throws_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000001','95000000-0000-0000-0000-000000000103',1,'Stale','Games','Boston, MA',42.36,-71.06,'US')$$,'PT409',null,'stale edit rejected');
select set_config('request.jwt.claim.sub','95222222-2222-2222-2222-222222222222',true);
select is(public.get_group_listing('95000000-0000-0000-0000-000000000001')->>'can_manage','false','other users cannot manage');
select is(public.get_group_listing('95000000-0000-0000-0000-000000000001')->>'area',null,'owner editing coordinates not projected to other users');
select is(jsonb_array_length(public.list_my_groups()),0,'owned list isolates accounts');
select throws_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000001','95000000-0000-0000-0000-000000000104',2,'Hijack','Games','Boston, MA',42.36,-71.06,'US')$$,'42501',null,'non-owner edit denied');
select throws_ok($$select public.remove_user_group('95000000-0000-0000-0000-000000000001',2)$$,'42501',null,'non-owner deletion denied');
select is(public.search_groups(42.36,-71.06,1)->'groups'->0->>'id','95000000-0000-0000-0000-000000000001','new group discoverable by other players');
select throws_ok($$update public.group_listings set name='Injected'$$,'42501',null,'raw table writes still denied');
select set_config('request.jwt.claim.sub','95111111-1111-1111-1111-111111111111',true);
select throws_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000002','95000000-0000-0000-0000-000000000105',null,'','Games','Boston, MA',42.36,-71.06,'US')$$,'22023',null,'empty name denied');
select throws_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000002','95000000-0000-0000-0000-000000000105',null,'Chess',E'\n\t','Boston, MA',42.36,-71.06,'US')$$,'22023',null,'whitespace-only description denied');
select throws_ok($$select public.save_user_group('95000000-0000-0000-0000-000000000002','95000000-0000-0000-0000-000000000105',null,'Chess','Games','Toronto',43.65,-79.38,'CA')$$,'22023',null,'unsupported area denied');
select throws_ok($$select public.remove_user_group('95000000-0000-0000-0000-000000000001',1)$$,'PT409',null,'stale deletion rejected');
select lives_ok($$select public.remove_user_group('95000000-0000-0000-0000-000000000001',2)$$,'owner removes listing');
select is(public.get_group_listing('95000000-0000-0000-0000-000000000001'),null,'removed listing unavailable');
select lives_ok($$select public.remove_user_group('95000000-0000-0000-0000-000000000001',2)$$,'deletion retry succeeds');
set local role anon;
select throws_ok($$select public.list_my_groups()$$,'42501',null,'anonymous owned list denied');
select * from finish();
rollback;
