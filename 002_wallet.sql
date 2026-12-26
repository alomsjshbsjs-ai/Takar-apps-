create table deposits (id uuid primary key default gen_random_uuid(), driver_id uuid not null references driver_wallets,
  amount_poisha bigint not null check (amount_poisha>0), trx_id text not null unique,
  status text not null default 'pending', created_at timestamptz default now());
alter table withdrawals add column bkash_number text, add column trx_id text;
alter table deposits enable row level security;
create policy own on deposits for select using (driver_id=auth.uid());
create policy own on withdrawals for select using (driver_id=auth.uid());

create function register_driver(p_name text, p_nid text, p_licence text) returns void
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null then raise exception 'Login required'; end if;
  insert into driver_profiles(user_id,name,nid_number,licence_number) values (auth.uid(),p_name,p_nid,p_licence);
  insert into driver_wallets(driver_id) values (auth.uid()) on conflict do nothing;
  update users set role='driver' where id=auth.uid() and role='customer';
end $$;

create function request_deposit(p_amount bigint, p_trx text) returns void
language sql security definer set search_path=public as $$
  insert into deposits(driver_id,amount_poisha,trx_id) values (auth.uid(),p_amount,upper(trim(p_trx)));
$$;

create function request_withdrawal(p_amount bigint, p_bkash text) returns void
language plpgsql security definer set search_path=public as $$
declare w uuid;
begin
  if p_amount is null or p_amount<=0 or coalesce(p_bkash,'') !~ '^01[3-9][0-9]{8}$' then raise exception 'Invalid amount or number'; end if;
  if exists(select 1 from users where id=auth.uid() and suspended) then raise exception 'Account suspended'; end if;
  update driver_wallets set balance_poisha=balance_poisha-p_amount
    where driver_id=auth.uid() and balance_poisha>=p_amount;
  if not found then raise exception 'Insufficient balance'; end if;
  insert into withdrawals(driver_id,amount_poisha,bkash_number) values (auth.uid(),p_amount,p_bkash) returning id into w;
  insert into wallet_transactions(driver_id,amount_poisha,reason,ref) values (auth.uid(),-p_amount,'withdrawal','wd:'||w);
end $$;

-- Admin: run only after checking the money in the bKash statement
create function approve_deposit(p_id uuid) returns void
language plpgsql security definer set search_path=public as $$
declare d deposits; c record;
begin
  if auth.uid() is not null and not exists(select 1 from admin_users where user_id=auth.uid() and can_manage_finance)
    then raise exception 'Not allowed'; end if;
  update deposits set status='approved' where id=p_id and status='pending' returning * into d;
  if not found then raise exception 'Not pending'; end if;
  update driver_wallets set balance_poisha=balance_poisha+d.amount_poisha where driver_id=d.driver_id;
  insert into wallet_transactions(driver_id,amount_poisha,reason,ref) values (d.driver_id,d.amount_poisha,'deposit','dep:'||d.id);
  for c in select * from commission_transactions where driver_id=d.driver_id and status='unpaid' order by created_at for update loop
    update driver_wallets set balance_poisha=balance_poisha-c.amount_poisha
      where driver_id=d.driver_id and balance_poisha>=c.amount_poisha;
    exit when not found;
    update commission_transactions set status='paid', paid_at=now() where id=c.id;
    insert into wallet_transactions(driver_id,amount_poisha,reason,ref) values (d.driver_id,-c.amount_poisha,'commission','comm:'||c.booking_id);
  end loop;
end $$;

-- Admin: pass the bKash TrxID once sent, or null to reject and return the money
create function settle_withdrawal(p_id uuid, p_trx text) returns void
language plpgsql security definer set search_path=public as $$
declare w withdrawals;
begin
  if auth.uid() is not null and not exists(select 1 from admin_users where user_id=auth.uid() and can_manage_finance)
    then raise exception 'Not allowed'; end if;
  update withdrawals set status=case when p_trx is null then 'rejected' else 'paid' end, trx_id=p_trx
    where id=p_id and status='pending' returning * into w;
  if not found then raise exception 'Not pending'; end if;
  if p_trx is null then
    update driver_wallets set balance_poisha=balance_poisha+w.amount_poisha where driver_id=w.driver_id;
    insert into wallet_transactions(driver_id,amount_poisha,reason,ref) values (w.driver_id,w.amount_poisha,'withdrawal rejected','wdr:'||w.id);
  end if;
end $$;

revoke execute on function register_driver(text,text,text), request_deposit(bigint,text),
  request_withdrawal(bigint,text), approve_deposit(uuid), settle_withdrawal(uuid,text) from public, anon;
grant execute on function register_driver(text,text,text), request_deposit(bigint,text),
  request_withdrawal(bigint,text), approve_deposit(uuid), settle_withdrawal(uuid,text) to authenticated;
