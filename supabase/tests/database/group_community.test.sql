begin;
create extension if not exists pgtap with schema extensions;
select plan(39);
insert into auth.users(id,email) values
 ('96111111-1111-1111-1111-111111111111','community-owner@example.test'),
 ('96222222-2222-2222-2222-222222222222','community-member@example.test'),
 ('96333333-3333-3333-3333-333333333333','community-outsider@example.test');
insert into public.profiles(id,owner_id,display_name) values
 ('96aaaaaa-1111-1111-1111-111111111111','96111111-1111-1111-1111-111111111111','Organizer'),
 ('96bbbbbb-2222-2222-2222-222222222222','96222222-2222-2222-2222-222222222222','Member'),
 ('96cccccc-3333-3333-3333-333333333333','96333333-3333-3333-3333-333333333333','Other player');
set local role authenticated;
select set_config('request.jwt.claim.sub','96111111-1111-1111-1111-111111111111',true);
select public.save_user_group('96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000101',null,'Community Chess','Local games','New York, NY',40.71,-74.01,'US');
select is(public.get_group_listing('96000000-0000-0000-0000-000000000001')->>'is_member','true','organizer automatically joins');
select is((public.get_group_listing('96000000-0000-0000-0000-000000000001')->>'member_count')::integer,1,'initial member count');
select throws_ok($$select public.set_group_membership('96000000-0000-0000-0000-000000000001',false)$$,'22023',null,'organizer cannot leave');
select set_config('request.jwt.claim.sub','96222222-2222-2222-2222-222222222222',true);
select throws_ok($$select public.list_group_members('96000000-0000-0000-0000-000000000001')$$,'42501',null,'outsider cannot read member list');
select throws_ok($$select public.group_message_history('96000000-0000-0000-0000-000000000001')$$,'42501',null,'outsider cannot read chat');
select lives_ok($$select public.set_group_membership('96000000-0000-0000-0000-000000000001',true)$$,'join immediately');
select lives_ok($$select public.set_group_membership('96000000-0000-0000-0000-000000000001',true)$$,'joining twice is idempotent');
select is(jsonb_array_length(public.list_my_groups()),1,'joined group is in My Groups');
select is(jsonb_array_length(public.list_group_members('96000000-0000-0000-0000-000000000001')->'members'),2,'member names available after joining');
select is(jsonb_array_length(public.list_group_members('96000000-0000-0000-0000-000000000001',null,1)->'members'),1,'member list page is bounded');
select is(public.list_group_members('96000000-0000-0000-0000-000000000001',(public.list_group_members('96000000-0000-0000-0000-000000000001',null,1)->>'next_cursor')::bigint,1)->'members'->0->>'id','96bbbbbb-2222-2222-2222-222222222222','member cursor reaches next profile');
select is(public.search_groups(40.71,-74.01,1)->'groups'->0->>'is_member','true','discovery projection includes membership');

select public.send_group_message('96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000201','Hello group');
select public.send_group_message('96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000201','Hello group');
select is(jsonb_array_length(public.group_message_history('96000000-0000-0000-0000-000000000001')->'messages'),1,'message retry does not duplicate');
select throws_ok($$select public.send_group_message('96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000201','Changed retry')$$,'22023',null,'message retry cannot change its body');
select public.send_group_message('96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000204','Second message');
select is(public.group_message_history('96000000-0000-0000-0000-000000000001',(public.group_message_history('96000000-0000-0000-0000-000000000001',null,1)->>'next_cursor')::bigint,1)->'messages'->0->>'body','Hello group','chat cursor reaches older messages');

select throws_ok($$select public.send_group_message('96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000202',' ')$$,'22023',null,'empty chat message denied');
select throws_ok($$select public.list_group_events('96000000-0000-0000-0000-000000000001',null,0)$$,'22023',null,'event paging is bounded');
select set_config('request.jwt.claim.sub','96111111-1111-1111-1111-111111111111',true);
select public.save_group_event('96000000-0000-0000-0000-000000000301','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000401',null,'Casual Chess','Bring a board',now()+interval '2 days','America/New_York','{"name":"Library","address":"1 Main St, New York, NY","latitude":40.71,"longitude":-74.01}');
select is(public.get_group_event('96000000-0000-0000-0000-000000000301')->>'title','Casual Chess','organizer creates event');
select lives_ok($$select public.save_group_event('96000000-0000-0000-0000-000000000301','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000401',null,'Casual Chess','Bring a board',now()+interval '2 days','America/New_York','{"name":"Library","address":"1 Main St, New York, NY","latitude":40.71,"longitude":-74.01}')$$,'event creation retry succeeds');
select is(jsonb_array_length(public.list_group_events('96000000-0000-0000-0000-000000000001')->'events'),1,'event retry does not duplicate');
select throws_ok($$select public.save_group_event('96000000-0000-0000-0000-000000000305','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000405',null,'Bad zone','',now()+interval '2 days','Invalid/Zone','{"name":"Library","address":"1 Main St","latitude":40.71,"longitude":-74.01}')$$,'22023',null,'invalid event time zone denied');
select throws_ok($$select public.save_group_event('96000000-0000-0000-0000-000000000305','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000405',null,'Bad address','',now()+interval '2 days','UTC','{}')$$,'22023',null,'exact address required');

select set_config('request.jwt.claim.sub','96222222-2222-2222-2222-222222222222',true);
select throws_ok($$select public.save_group_event('96000000-0000-0000-0000-000000000302','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000402',null,'Unauthorized','',now()+interval '2 days','UTC','{"name":"Library","address":"1 Main St","latitude":40.71,"longitude":-74.01}')$$,'42501',null,'ordinary member cannot create events');
select public.respond_group_event('96000000-0000-0000-0000-000000000301',1,true);
select public.respond_group_event('96000000-0000-0000-0000-000000000301',1,true);
select is((public.get_group_event('96000000-0000-0000-0000-000000000301')->>'going_count')::integer,1,'RSVP retry does not duplicate attendance');
select set_config('request.jwt.claim.sub','96111111-1111-1111-1111-111111111111',true);
select public.save_group_event('96000000-0000-0000-0000-000000000301','96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000403',1,'Casual Chess Updated','Bring a board',now()+interval '3 days','America/New_York','{"name":"Library","address":"1 Main St, New York, NY","latitude":40.71,"longitude":-74.01}');
select is((public.get_group_event('96000000-0000-0000-0000-000000000301')->>'going_count')::integer,0,'event edits require attendance reconfirmation');
select set_config('request.jwt.claim.sub','96222222-2222-2222-2222-222222222222',true);
select throws_ok($$select public.respond_group_event('96000000-0000-0000-0000-000000000301',1,true)$$,'PT409',null,'stale RSVP denied');
select public.respond_group_event('96000000-0000-0000-0000-000000000301',2,true);
select public.set_group_membership('96000000-0000-0000-0000-000000000001',false);
select is(jsonb_array_length(public.list_my_groups()),0,'leaving removes joined group from My Groups');
select throws_ok($$select public.get_group_event('96000000-0000-0000-0000-000000000301')$$,'42501',null,'leaving revokes event access');
select throws_ok($$select public.send_group_message('96000000-0000-0000-0000-000000000001','96000000-0000-0000-0000-000000000203','After leaving')$$,'42501',null,'leaving revokes chat posting');
select set_config('request.jwt.claim.sub','96111111-1111-1111-1111-111111111111',true);
select is((public.get_group_event('96000000-0000-0000-0000-000000000301')->>'going_count')::integer,0,'leaving removes RSVP');
select throws_ok($$select public.cancel_group_event('96000000-0000-0000-0000-000000000301',1)$$,'PT409',null,'stale cancellation rejected');
select lives_ok($$select public.cancel_group_event('96000000-0000-0000-0000-000000000301',2)$$,'organizer cancels event');
select lives_ok($$select public.cancel_group_event('96000000-0000-0000-0000-000000000301',2)$$,'cancel retry is idempotent');
select is(public.get_group_event('96000000-0000-0000-0000-000000000301')->>'status','cancelled','cancelled event stays readable');
select throws_ok($$select public.respond_group_event('96000000-0000-0000-0000-000000000301',3,true)$$,'PT409',null,'cancelled event cannot receive RSVPs');

select throws_ok($$select * from public.group_messages$$,'42501',null,'raw chat reads denied');
select throws_ok($$insert into public.group_members(group_id,profile_id) values('96000000-0000-0000-0000-000000000001','96cccccc-3333-3333-3333-333333333333')$$,'42501',null,'cannot forge another membership');
select public.remove_user_group('96000000-0000-0000-0000-000000000001',1);
select throws_ok($$select public.group_message_history('96000000-0000-0000-0000-000000000001')$$,'42501',null,'group removal revokes chat access');
set local role anon;
select throws_ok($$select public.set_group_membership('96000000-0000-0000-0000-000000000001',true)$$,'42501',null,'anonymous join denied');
select * from finish();
rollback;
