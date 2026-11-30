-- Pedidos de acesso: quem não pode mudar algo (ligar o assistente, abrir um
-- módulo) pede ao dono pelo app. O dono vê os pedidos em Acessos e no Início.
-- Idempotente.

create table if not exists public.pedidos_acesso (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  -- assistente = ligar o assistente de IA; modulo = liberar um módulo.
  motivo text not null check (motivo in ('assistente', 'modulo')),
  modulo text,
  status text not null default 'aberto' check (status in ('aberto', 'resolvido')),
  created_at timestamptz not null default now(),
  resolvido_em timestamptz
);

-- Um pedido aberto por pessoa e assunto (pedir de novo não duplica).
create unique index if not exists pedidos_acesso_aberto
  on public.pedidos_acesso (empresa_id, user_id, motivo, coalesce(modulo, ''))
  where status = 'aberto';

alter table public.pedidos_acesso enable row level security;
grant select, insert, update, delete on public.pedidos_acesso to authenticated;

drop policy if exists "pedidos_acesso_pede" on public.pedidos_acesso;
create policy "pedidos_acesso_pede" on public.pedidos_acesso
  for insert to authenticated
  with check (user_id = auth.uid() and status = 'aberto' and public.membro_ativo(empresa_id));

drop policy if exists "pedidos_acesso_ver" on public.pedidos_acesso;
create policy "pedidos_acesso_ver" on public.pedidos_acesso
  for select to authenticated
  using (user_id = auth.uid() or public.eh_dono(empresa_id));

drop policy if exists "pedidos_acesso_dono_resolve" on public.pedidos_acesso;
create policy "pedidos_acesso_dono_resolve" on public.pedidos_acesso
  for update to authenticated
  using (public.eh_dono(empresa_id))
  with check (public.eh_dono(empresa_id));

drop policy if exists "pedidos_acesso_dono_apaga" on public.pedidos_acesso;
create policy "pedidos_acesso_dono_apaga" on public.pedidos_acesso
  for delete to authenticated
  using (public.eh_dono(empresa_id));
