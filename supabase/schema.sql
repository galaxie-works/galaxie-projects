-- ============================================================================
-- Galaxie Projects — schema do banco (Supabase / Postgres)
-- ============================================================================
-- Como usar: Supabase Dashboard -> SQL Editor -> cole este arquivo inteiro ->
-- Run. Pode rodar de novo com segurança (usa IF NOT EXISTS / DROP POLICY IF
-- EXISTS), então serve também para reaplicar depois de alguma alteração.
-- ============================================================================

create extension if not exists "pgcrypto";

-- ----------------------------------------------------------------------------
-- EMPRESAS — uma linha por usuário (dono da conta). Criada no onboarding.
-- ----------------------------------------------------------------------------
create table if not exists public.empresas (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  nome text not null,
  cnpj text,
  descricao text,
  modo_operacao text, -- como o usuário conduz as obras (texto livre)
  created_at timestamptz not null default now(),
  unique (owner_id)
);

-- Serviços que a empresa realiza (ids de src/lib/servicos.ts), escolhidos no
-- onboarding e editáveis em /empresa. Coluna adicionada depois da versão
-- inicial, por isso o ALTER separado: pode rodar de novo sem problema.
alter table public.empresas
  add column if not exists servicos text[] not null default '{}';

-- ----------------------------------------------------------------------------
-- EQUIPE — pessoas que trabalham com o dono da empresa
-- ----------------------------------------------------------------------------
create table if not exists public.equipe (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  nome text not null,
  funcao text, -- o que a pessoa faz / responsabilidade
  telefone text, -- telefone profissional
  -- Cadastro completo (migration 20261127130000_equipe_cadastro_completo.sql)
  foto_caminho text, -- bucket privado "arquivos": <empresa_id>/equipe/...
  telefone_pessoal text,
  email text,
  cpf text,
  data_nascimento date,
  cep text,
  endereco text,
  bairro text,
  cidade text,
  uf text,
  vinculo text check (vinculo is null or vinculo in ('clt', 'autonomo', 'mei', 'empreiteiro', 'diarista', 'socio', 'outro')),
  valor_diaria numeric(14, 2) check (valor_diaria is null or valor_diaria >= 0),
  chave_pix text,
  data_inicio date,
  contato_emergencia_nome text,
  contato_emergencia_telefone text,
  observacoes text,
  created_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- CLIENTES — pessoa física ou jurídica
-- ----------------------------------------------------------------------------
create table if not exists public.clientes (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  tipo text not null check (tipo in ('PF', 'PJ')),
  nome text not null, -- nome (PF) ou nome fantasia (PJ)
  cpf text,
  cnpj text,
  razao_social text,
  email text,
  telefone text,
  endereco text,
  created_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- PROJETOS — cada cliente pode ter 1 ou mais projetos (obras)
-- ----------------------------------------------------------------------------
create table if not exists public.projetos (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  cliente_id uuid not null references public.clientes (id) on delete cascade,
  nome text not null,
  status text not null default 'planejamento'
    check (status in ('planejamento', 'em_execucao', 'pausado', 'completo')),
  percentual_conclusao int not null default 0
    check (percentual_conclusao between 0 and 100),
  data_inicio date,
  data_prazo date,
  orcamento_total numeric(14, 2) default 0,
  created_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- ETAPAS — tarefas/fases de um projeto, cada uma com um responsável
-- ----------------------------------------------------------------------------
create table if not exists public.etapas (
  id uuid primary key default gen_random_uuid(),
  projeto_id uuid not null references public.projetos (id) on delete cascade,
  nome text not null,
  responsavel_id uuid references public.equipe (id) on delete set null,
  status text not null default 'pendente'
    check (status in ('pendente', 'em_andamento', 'concluida')),
  data_prazo date,
  ordem int not null default 0,
  created_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- COMPRAS — materiais/gastos de um projeto, cada uma com um responsável
-- ----------------------------------------------------------------------------
create table if not exists public.compras (
  id uuid primary key default gen_random_uuid(),
  projeto_id uuid not null references public.projetos (id) on delete cascade,
  descricao text not null,
  valor numeric(14, 2) not null default 0,
  responsavel_id uuid references public.equipe (id) on delete set null,
  data date default current_date,
  created_at timestamptz not null default now()
);


-- ----------------------------------------------------------------------------
-- PREÇOS DOS SERVIÇOS — tabela de preços da empresa: para cada serviço que
-- ela faz (ids de src/lib/servicos.ts), a unidade de cobrança e o valor.
-- Unidades: m2 (metro quadrado), ml (metro linear), un (unidade/peça),
-- m3 (metro cúbico), vb (verba / preço fechado), dia (diária).
-- ----------------------------------------------------------------------------
create table if not exists public.precos_servicos (
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  servico_id text not null,
  unidade text not null default 'm2'
    check (unidade in ('m2', 'ml', 'un', 'm3', 'vb', 'dia')),
  preco numeric(14, 2) not null default 0 check (preco >= 0),
  updated_at timestamptz not null default now(),
  primary key (empresa_id, servico_id)
);

-- ----------------------------------------------------------------------------
-- ÁREAS DO PROJETO — partes da obra medidas separadamente
-- (ex.: Garagem, Área da piscina, Escada do deck).
-- ----------------------------------------------------------------------------
create table if not exists public.projeto_areas (
  id uuid primary key default gen_random_uuid(),
  projeto_id uuid not null references public.projetos (id) on delete cascade,
  nome text not null,
  observacao text,
  ordem int not null default 0,
  created_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- ITENS DO ORÇAMENTO — um serviço medido numa área. O preço unitário é
-- copiado da tabela de preços no momento do orçamento, para que mudar o
-- preço depois não altere orçamentos já feitos. `memoria_calculo` guarda a
-- conta digitada ou ditada (ex.: "5,2 x 3,4 + 2 x 1,5").
-- ----------------------------------------------------------------------------
create table if not exists public.projeto_itens (
  id uuid primary key default gen_random_uuid(),
  area_id uuid not null references public.projeto_areas (id) on delete cascade,
  projeto_id uuid not null references public.projetos (id) on delete cascade,
  servico_id text,
  descricao text,
  unidade text not null default 'm2'
    check (unidade in ('m2', 'ml', 'un', 'm3', 'vb', 'dia')),
  quantidade numeric(14, 3) not null default 0 check (quantidade >= 0),
  memoria_calculo text,
  preco_unitario numeric(14, 2) not null default 0 check (preco_unitario >= 0),
  total numeric(16, 2) generated always as (round(quantidade * preco_unitario, 2)) stored,
  ordem int not null default 0,
  created_at timestamptz not null default now(),
  check (servico_id is not null or descricao is not null)
);

-- ============================================================================
-- ROW LEVEL SECURITY
-- Cada usuário só vê/edita os dados da própria empresa (owner_id = auth.uid())
-- ============================================================================

alter table public.empresas enable row level security;
alter table public.equipe enable row level security;
alter table public.clientes enable row level security;
alter table public.projetos enable row level security;
alter table public.etapas enable row level security;
alter table public.compras enable row level security;
alter table public.precos_servicos enable row level security;
alter table public.projeto_areas enable row level security;
alter table public.projeto_itens enable row level security;

-- Projetos novos do Supabase não dão mais acesso automático às tabelas do
-- schema public para a API. Sem este GRANT, toda leitura e escrita do app
-- falha com "permission denied for table ...". Quem logou só enxerga as
-- próprias linhas por causa das políticas de RLS abaixo; visitante (anon)
-- continua sem acesso.
grant select, insert, update, delete on
  public.empresas, public.equipe, public.clientes,
  public.projetos, public.etapas, public.compras,
  public.precos_servicos, public.projeto_areas, public.projeto_itens
to authenticated;

drop policy if exists "empresas_select_own" on public.empresas;
drop policy if exists "empresas_insert_own" on public.empresas;
drop policy if exists "empresas_update_own" on public.empresas;
drop policy if exists "empresas_delete_own" on public.empresas;

create policy "empresas_select_own" on public.empresas
  for select using (owner_id = auth.uid());
create policy "empresas_insert_own" on public.empresas
  for insert with check (owner_id = auth.uid());
create policy "empresas_update_own" on public.empresas
  for update using (owner_id = auth.uid());
create policy "empresas_delete_own" on public.empresas
  for delete using (owner_id = auth.uid());

-- Tabelas filhas: a posse é verificada via join com empresas.owner_id
drop policy if exists "equipe_all_own" on public.equipe;
create policy "equipe_all_own" on public.equipe
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  );

drop policy if exists "clientes_all_own" on public.clientes;
create policy "clientes_all_own" on public.clientes
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  );

drop policy if exists "projetos_all_own" on public.projetos;
create policy "projetos_all_own" on public.projetos
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  );

drop policy if exists "etapas_all_own" on public.etapas;
create policy "etapas_all_own" on public.etapas
  for all using (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  ) with check (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  );

drop policy if exists "compras_all_own" on public.compras;
create policy "compras_all_own" on public.compras
  for all using (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  ) with check (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  );

drop policy if exists "precos_servicos_all_own" on public.precos_servicos;
create policy "precos_servicos_all_own" on public.precos_servicos
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  );

drop policy if exists "projeto_areas_all_own" on public.projeto_areas;
create policy "projeto_areas_all_own" on public.projeto_areas
  for all using (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  ) with check (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  );

drop policy if exists "projeto_itens_all_own" on public.projeto_itens;
create policy "projeto_itens_all_own" on public.projeto_itens
  for all using (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  ) with check (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  );

-- ============================================================================
-- salvar_orcamento: grava de uma vez as áreas e itens de um projeto
-- (substitui os anteriores) e atualiza projetos.orcamento_total com a soma.
-- Uma chamada só, em transação: serve para a tela e, depois, para o
-- assistente por voz/IA montar o orçamento a partir de uma fala.
--
-- p_areas: [{ "nome": "Garagem", "observacao": null, "itens": [
--   { "servico_id": "ceramica-porcelanato", "descricao": null, "unidade": "m2",
--     "quantidade": 71.11, "memoria_calculo": null, "preco_unitario": 140 } ] }]
--
-- Roda com as permissões de quem chama (security invoker), então o RLS
-- acima continua valendo.
-- ============================================================================
create or replace function public.salvar_orcamento(p_projeto_id uuid, p_areas jsonb)
returns numeric
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_area jsonb;
  v_area_ordem bigint;
  v_area_id uuid;
  v_total numeric;
  v_tinha_itens boolean;
begin
  if not exists (select 1 from public.projetos where id = p_projeto_id) then
    raise exception 'Projeto não encontrado';
  end if;

  v_tinha_itens := exists (select 1 from public.projeto_itens where projeto_id = p_projeto_id);
  delete from public.projeto_areas where projeto_id = p_projeto_id;

  for v_area, v_area_ordem in
    select value, ordinality from jsonb_array_elements(coalesce(p_areas, '[]'::jsonb)) with ordinality
  loop
    insert into public.projeto_areas (projeto_id, nome, observacao, ordem)
    values (
      p_projeto_id,
      coalesce(nullif(trim(v_area ->> 'nome'), ''), 'Área ' || v_area_ordem),
      nullif(trim(v_area ->> 'observacao'), ''),
      v_area_ordem
    )
    returning id into v_area_id;

    insert into public.projeto_itens
      (area_id, projeto_id, servico_id, descricao, unidade, quantidade, memoria_calculo, preco_unitario, ordem)
    select
      v_area_id,
      p_projeto_id,
      nullif(item ->> 'servico_id', ''),
      nullif(trim(item ->> 'descricao'), ''),
      coalesce(nullif(item ->> 'unidade', ''), 'm2'),
      coalesce((item ->> 'quantidade')::numeric, 0),
      nullif(trim(item ->> 'memoria_calculo'), ''),
      coalesce((item ->> 'preco_unitario')::numeric, 0),
      ordem
    from jsonb_array_elements(coalesce(v_area -> 'itens', '[]'::jsonb)) with ordinality as t(item, ordem);
  end loop;

  select coalesce(sum(total), 0) into v_total
  from public.projeto_itens where projeto_id = p_projeto_id;

  -- Projeto que nunca teve itens mantém o valor digitado à mão; se tinha
  -- e todos foram removidos, o total calculado vai a zero.
  if v_tinha_itens or exists (select 1 from public.projeto_itens where projeto_id = p_projeto_id) then
    update public.projetos set orcamento_total = v_total where id = p_projeto_id;
  end if;

  return v_total;
end;
$$;

revoke all on function public.salvar_orcamento(uuid, jsonb) from public, anon;
grant execute on function public.salvar_orcamento(uuid, jsonb) to authenticated;

-- ============================================================================
-- CRM — Cliente 360 (fase 1)
-- Fase do cliente (automática + ajuste manual), temperatura, origem,
-- responsável, follow-up e atividades (linha do tempo do cliente).
-- A fase automática é calculada no app a partir das obras (src/lib/crm.ts);
-- fase_manual guarda só o ajuste feito à mão.
-- Pode rodar de novo com segurança.
-- ============================================================================

alter table public.clientes
  add column if not exists fase_manual text
    check (fase_manual in ('lead', 'prospect', 'proposta', 'cliente', 'pos_venda', 'inativo')),
  add column if not exists temperatura text
    check (temperatura in ('frio', 'morno', 'quente')),
  add column if not exists origem text,
  add column if not exists responsavel_id uuid references public.equipe (id) on delete set null,
  add column if not exists tags text[] not null default '{}',
  add column if not exists proximo_followup_em date,
  add column if not exists observacoes text;

-- ATIVIDADES — notas, ligações, mensagens e visitas ligadas ao cliente.
-- Na fase 2 ganham tarefa com prazo e vínculo com negócio.
create table if not exists public.atividades (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  cliente_id uuid not null references public.clientes (id) on delete cascade,
  projeto_id uuid references public.projetos (id) on delete set null,
  tipo text not null default 'nota'
    check (tipo in ('nota', 'ligacao', 'whatsapp', 'visita', 'reuniao', 'email', 'audio')),
  texto text not null,
  responsavel_id uuid references public.equipe (id) on delete set null,
  ocorreu_em timestamptz not null default now(),
  created_at timestamptz not null default now()
);

alter table public.atividades enable row level security;
grant select, insert, update, delete on public.atividades to authenticated;

drop policy if exists "atividades_all_own" on public.atividades;
create policy "atividades_all_own" on public.atividades
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
    and cliente_id in (
      select c.id from public.clientes c
      join public.empresas e on e.id = c.empresa_id
      where e.owner_id = auth.uid()
    )
  );

create index if not exists idx_atividades_cliente on public.atividades (cliente_id, ocorreu_em desc);

-- ============================================================================
-- FUNIL DE NEGÓCIOS (fase 2 do CRM)
-- ============================================================================
-- NEGÓCIOS — cada oportunidade de venda de um cliente. O orçamento fica no
-- próprio negócio (projeto_areas/projeto_itens com negocio_id) até ser
-- ganho; ganhar cria a obra e passa as áreas e itens para ela.
create table if not exists public.negocios (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  cliente_id uuid not null references public.clientes (id) on delete cascade,
  titulo text not null,
  fase text not null default 'novo'
    check (fase in ('novo', 'visita_agendada', 'medicao', 'orcamento_enviado',
                    'negociacao', 'contrato_assinado', 'ganho', 'perdido')),
  valor_estimado numeric(14, 2),
  orcamento_total numeric(14, 2) not null default 0,
  valor_fechado numeric(14, 2),
  probabilidade int check (probabilidade between 0 and 100),
  previsao_fechamento date,
  motivo_perda text,
  responsavel_id uuid references public.equipe (id) on delete set null,
  projeto_id uuid references public.projetos (id) on delete set null,
  ordem int not null default 0,
  fase_alterada_em timestamptz not null default now(),
  fechado_em timestamptz,
  created_at timestamptz not null default now(),
  check (fase <> 'perdido' or motivo_perda is not null)
);

alter table public.negocios enable row level security;
grant select, insert, update, delete on public.negocios to authenticated;

drop policy if exists "negocios_all_own" on public.negocios;
create policy "negocios_all_own" on public.negocios
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
    and cliente_id in (
      select c.id from public.clientes c
      join public.empresas e on e.id = c.empresa_id
      where e.owner_id = auth.uid()
    )
    and (projeto_id is null or projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    ))
  );

create index if not exists idx_negocios_empresa on public.negocios (empresa_id, fase, ordem);
create index if not exists idx_negocios_cliente on public.negocios (cliente_id);

-- Orçamento do negócio: áreas e itens passam a poder pertencer a um negócio
-- (sem obra ainda) ou a uma obra.
alter table public.projeto_areas alter column projeto_id drop not null;
alter table public.projeto_areas
  add column if not exists negocio_id uuid references public.negocios (id) on delete cascade;
alter table public.projeto_areas drop constraint if exists projeto_areas_dono_check;
alter table public.projeto_areas add constraint projeto_areas_dono_check
  check (projeto_id is not null or negocio_id is not null);

alter table public.projeto_itens alter column projeto_id drop not null;
alter table public.projeto_itens
  add column if not exists negocio_id uuid references public.negocios (id) on delete cascade;
alter table public.projeto_itens drop constraint if exists projeto_itens_dono_check;
alter table public.projeto_itens add constraint projeto_itens_dono_check
  check (projeto_id is not null or negocio_id is not null);

create index if not exists idx_projeto_areas_negocio on public.projeto_areas (negocio_id);
create index if not exists idx_projeto_itens_negocio on public.projeto_itens (negocio_id);

drop policy if exists "projeto_areas_all_own" on public.projeto_areas;
create policy "projeto_areas_all_own" on public.projeto_areas
  for all using (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
    or negocio_id in (
      select n.id from public.negocios n
      join public.empresas e on e.id = n.empresa_id
      where e.owner_id = auth.uid()
    )
  ) with check (
    (projeto_id is null or projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    ))
    and (negocio_id is null or negocio_id in (
      select n.id from public.negocios n
      join public.empresas e on e.id = n.empresa_id
      where e.owner_id = auth.uid()
    ))
  );

drop policy if exists "projeto_itens_all_own" on public.projeto_itens;
create policy "projeto_itens_all_own" on public.projeto_itens
  for all using (
    projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
    or negocio_id in (
      select n.id from public.negocios n
      join public.empresas e on e.id = n.empresa_id
      where e.owner_id = auth.uid()
    )
  ) with check (
    (projeto_id is null or projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    ))
    and (negocio_id is null or negocio_id in (
      select n.id from public.negocios n
      join public.empresas e on e.id = n.empresa_id
      where e.owner_id = auth.uid()
    ))
  );

-- salvar_orcamento_negocio: igual a salvar_orcamento, mas grava no negócio
-- e atualiza negocios.orcamento_total. Mesmo formato de p_areas.
create or replace function public.salvar_orcamento_negocio(p_negocio_id uuid, p_areas jsonb)
returns numeric
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_area jsonb;
  v_area_ordem bigint;
  v_area_id uuid;
  v_total numeric;
begin
  if not exists (select 1 from public.negocios where id = p_negocio_id) then
    raise exception 'Negócio não encontrado';
  end if;

  delete from public.projeto_areas where negocio_id = p_negocio_id and projeto_id is null;

  for v_area, v_area_ordem in
    select value, ordinality from jsonb_array_elements(coalesce(p_areas, '[]'::jsonb)) with ordinality
  loop
    insert into public.projeto_areas (negocio_id, nome, observacao, ordem)
    values (
      p_negocio_id,
      coalesce(nullif(trim(v_area ->> 'nome'), ''), 'Área ' || v_area_ordem),
      nullif(trim(v_area ->> 'observacao'), ''),
      v_area_ordem
    )
    returning id into v_area_id;

    insert into public.projeto_itens
      (area_id, negocio_id, servico_id, descricao, unidade, quantidade, memoria_calculo, preco_unitario, ordem)
    select
      v_area_id,
      p_negocio_id,
      nullif(item ->> 'servico_id', ''),
      nullif(trim(item ->> 'descricao'), ''),
      coalesce(nullif(item ->> 'unidade', ''), 'm2'),
      coalesce((item ->> 'quantidade')::numeric, 0),
      nullif(trim(item ->> 'memoria_calculo'), ''),
      coalesce((item ->> 'preco_unitario')::numeric, 0),
      ordem
    from jsonb_array_elements(coalesce(v_area -> 'itens', '[]'::jsonb)) with ordinality as t(item, ordem);
  end loop;

  select coalesce(sum(total), 0) into v_total
  from public.projeto_itens where negocio_id = p_negocio_id and projeto_id is null;

  update public.negocios set orcamento_total = v_total where id = p_negocio_id;
  return v_total;
end;
$$;

revoke all on function public.salvar_orcamento_negocio(uuid, jsonb) from public, anon;
grant execute on function public.salvar_orcamento_negocio(uuid, jsonb) to authenticated;

-- ganhar_negocio: cria a obra (em planejamento) com o orçamento do negócio,
-- passa as áreas e itens para ela e marca o negócio como ganho. Tudo numa
-- transação. Se o negócio já tem obra, só marca ganho. Devolve o id da obra.
create or replace function public.ganhar_negocio(p_negocio_id uuid)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_neg public.negocios;
  v_projeto uuid;
  v_valor numeric;
begin
  select * into v_neg from public.negocios where id = p_negocio_id for update;
  if not found then
    raise exception 'Negócio não encontrado';
  end if;

  v_valor := coalesce(v_neg.valor_fechado, nullif(v_neg.orcamento_total, 0), v_neg.valor_estimado, 0);
  v_projeto := v_neg.projeto_id;

  if v_projeto is null then
    insert into public.projetos (empresa_id, cliente_id, nome, status, orcamento_total)
    values (v_neg.empresa_id, v_neg.cliente_id, v_neg.titulo, 'planejamento', v_valor)
    returning id into v_projeto;

    update public.projeto_areas set projeto_id = v_projeto, negocio_id = null
    where negocio_id = p_negocio_id and projeto_id is null;
    update public.projeto_itens set projeto_id = v_projeto, negocio_id = null
    where negocio_id = p_negocio_id and projeto_id is null;
  end if;

  update public.negocios
  set fase = 'ganho', projeto_id = v_projeto, valor_fechado = nullif(v_valor, 0), motivo_perda = null
  where id = p_negocio_id;

  return v_projeto;
end;
$$;

revoke all on function public.ganhar_negocio(uuid) from public, anon;
grant execute on function public.ganhar_negocio(uuid) to authenticated;

-- Atividades ganham vínculo com negócio e os tipos tarefa e sistema.
-- (Lista completa de tipos, igual em todas as frentes do CRM.)
alter table public.atividades
  add column if not exists negocio_id uuid references public.negocios (id) on delete set null;
-- Se a coluna já existia sem FK (criada antes da tabela negocios), liga agora.
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.atividades'::regclass and conname = 'atividades_negocio_id_fkey'
  ) then
    alter table public.atividades
      add constraint atividades_negocio_id_fkey
      foreign key (negocio_id) references public.negocios (id) on delete set null;
  end if;
end $$;
alter table public.atividades drop constraint if exists atividades_tipo_check;
alter table public.atividades add constraint atividades_tipo_check
  check (tipo in ('nota', 'ligacao', 'whatsapp', 'visita', 'reuniao', 'email', 'audio', 'tarefa', 'sistema'));

-- Toda criação e mudança de fase de negócio entra na linha do tempo do cliente.
create or replace function public.negocio_fase_rotulo(p_fase text)
returns text language sql immutable as $$
  select case p_fase
    when 'novo' then 'Novo'
    when 'visita_agendada' then 'Visita agendada'
    when 'medicao' then 'Medição'
    when 'orcamento_enviado' then 'Orçamento enviado'
    when 'negociacao' then 'Negociação'
    when 'contrato_assinado' then 'Contrato assinado'
    when 'ganho' then 'Ganho'
    when 'perdido' then 'Perdido'
    else p_fase end
$$;

create or replace function public.negocios_registrar_fase()
returns trigger language plpgsql security invoker as $$
begin
  if tg_op = 'INSERT' then
    insert into public.atividades (empresa_id, cliente_id, negocio_id, projeto_id, tipo, texto)
    values (new.empresa_id, new.cliente_id, new.id, new.projeto_id, 'sistema',
            'Negócio aberto: ' || new.titulo || ' (' || public.negocio_fase_rotulo(new.fase) || ')');
  elsif new.fase is distinct from old.fase then
    insert into public.atividades (empresa_id, cliente_id, negocio_id, projeto_id, tipo, texto)
    values (new.empresa_id, new.cliente_id, new.id, new.projeto_id, 'sistema',
            new.titulo || ': ' || public.negocio_fase_rotulo(old.fase) || ' → '
              || public.negocio_fase_rotulo(new.fase)
              || case when new.fase = 'perdido' then ' (' || new.motivo_perda || ')' else '' end);
  end if;
  return new;
end;
$$;

create or replace function public.negocios_antes_salvar()
returns trigger language plpgsql as $$
begin
  if tg_op = 'UPDATE' and new.fase is distinct from old.fase then
    new.fase_alterada_em := now();
  end if;
  if new.fase in ('ganho', 'perdido') and (tg_op = 'INSERT' or old.fase not in ('ganho', 'perdido')) then
    new.fechado_em := now();
  elsif new.fase not in ('ganho', 'perdido') then
    new.fechado_em := null;
  end if;
  return new;
end;
$$;

drop trigger if exists negocios_antes_salvar on public.negocios;
create trigger negocios_antes_salvar before insert or update on public.negocios
  for each row execute function public.negocios_antes_salvar();

drop trigger if exists negocios_registrar_fase on public.negocios;
create trigger negocios_registrar_fase after insert or update of fase on public.negocios
  for each row execute function public.negocios_registrar_fase();

-- ============================================================================
-- CRM — Pós-venda (frente D)
-- Garantia, pesquisa de satisfação (0 a 10), pedido de avaliação no Google,
-- revisões periódicas por serviço, chamados de assistência e indicações.
-- Ao marcar a obra como completa, o banco cria garantia, pesquisa (7 dias),
-- avaliação (10 dias) e as revisões dos serviços do orçamento.
-- Pode rodar de novo com segurança.
-- ============================================================================

alter table public.empresas
  add column if not exists garantia_meses integer not null default 12
    check (garantia_meses between 0 and 120),
  add column if not exists link_avaliacao_google text;

-- Quem indicou este cliente (indicação vira cliente lead com origem "Indicação").
alter table public.clientes
  add column if not exists indicado_por_id uuid references public.clientes (id) on delete set null;

create table if not exists public.pos_venda (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  cliente_id uuid not null references public.clientes (id) on delete cascade,
  projeto_id uuid references public.projetos (id) on delete cascade,
  tipo text not null
    check (tipo in ('garantia', 'pesquisa', 'avaliacao', 'revisao', 'assistencia', 'indicacao')),
  titulo text not null,
  texto text,
  -- Revisão: serviço do orçamento (ids de src/lib/servicos.ts).
  servico_id text,
  -- Indicação: o cliente novo criado a partir dela.
  indicado_cliente_id uuid references public.clientes (id) on delete set null,
  vence_em date,
  status text not null default 'aberto' check (status in ('aberto', 'agendado', 'resolvido')),
  nota_0_10 integer check (nota_0_10 between 0 and 10),
  resolvido_em timestamptz,
  created_at timestamptz not null default now()
);

alter table public.pos_venda enable row level security;
grant select, insert, update, delete on public.pos_venda to authenticated;

drop policy if exists "pos_venda_all_own" on public.pos_venda;
create policy "pos_venda_all_own" on public.pos_venda
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
    and cliente_id in (
      select c.id from public.clientes c
      join public.empresas e on e.id = c.empresa_id
      where e.owner_id = auth.uid()
    )
  );

create index if not exists idx_pos_venda_cliente on public.pos_venda (cliente_id, vence_em);
create index if not exists idx_pos_venda_projeto on public.pos_venda (projeto_id);
create index if not exists idx_pos_venda_empresa_aberto on public.pos_venda (empresa_id, vence_em)
  where status <> 'resolvido';

-- Intervalo de revisão (meses) por serviço. null = serviço sem revisão periódica.
create or replace function public.revisao_meses_servico(p_servico text)
returns integer
language sql
immutable
as $$
  select case
    when p_servico in ('ar-condicionado', 'casa-maquinas', 'aquecimento-piscina', 'portao-automatico') then 6
    when p_servico in (
      'imper-laje', 'imper-banheiro', 'imper-piscina', 'imper-baldrame',
      'telhado-novo', 'reforma-telhado', 'calhas-rufos',
      'fotovoltaico', 'aquecimento-solar', 'aquecedor', 'spda', 'incendio', 'cerca-eletrica',
      'granilite', 'fulget', 'cimento-queimado', 'piso-epoxi', 'restauracao-pisos',
      'pedras-naturais', 'madeira', 'deck-madeira', 'verniz-madeira'
    ) then 12
    when p_servico in ('pintura-externa', 'textura-grafiato') then 24
    else null
  end
$$;

-- Cria o pós-venda de uma obra concluída. Não duplica: se a garantia já
-- existe, não faz nada. Devolve quantos itens criou.
create or replace function public.gerar_pos_venda(p_projeto_id uuid)
returns integer
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_proj record;
  v_meses integer;
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_criados integer := 0;
  v_n integer;
begin
  select p.id, p.empresa_id, p.cliente_id, p.nome into v_proj
  from public.projetos p where p.id = p_projeto_id;
  if not found then
    return 0;
  end if;

  if exists (
    select 1 from public.pos_venda where projeto_id = p_projeto_id and tipo = 'garantia'
  ) then
    return 0;
  end if;

  select coalesce(e.garantia_meses, 12) into v_meses from public.empresas e where e.id = v_proj.empresa_id;

  insert into public.pos_venda (empresa_id, cliente_id, projeto_id, tipo, titulo, texto, vence_em)
  values
    (v_proj.empresa_id, v_proj.cliente_id, v_proj.id, 'garantia', 'Garantia da obra',
      format('Garantia de %s meses a partir da entrega.', v_meses),
      (v_hoje + make_interval(months => v_meses))::date),
    (v_proj.empresa_id, v_proj.cliente_id, v_proj.id, 'pesquisa', 'Pesquisa de satisfação',
      'De 0 a 10, quanto o cliente recomendaria a empresa?', v_hoje + 7),
    (v_proj.empresa_id, v_proj.cliente_id, v_proj.id, 'avaliacao', 'Pedir avaliação no Google',
      'Mandar o link de avaliação pelo WhatsApp.', v_hoje + 10);
  v_criados := 3;

  insert into public.pos_venda (empresa_id, cliente_id, projeto_id, tipo, titulo, servico_id, vence_em)
  select v_proj.empresa_id, v_proj.cliente_id, v_proj.id, 'revisao', 'Revisão periódica', s.servico_id,
    (v_hoje + make_interval(months => public.revisao_meses_servico(s.servico_id)))::date
  from (
    select distinct i.servico_id from public.projeto_itens i
    where i.projeto_id = p_projeto_id and i.servico_id is not null
  ) s
  where public.revisao_meses_servico(s.servico_id) is not null;
  get diagnostics v_n = row_count;
  v_criados := v_criados + v_n;

  -- A pesquisa vira o próximo follow-up do cliente quando ele não tem um futuro.
  update public.clientes
  set proximo_followup_em = v_hoje + 7
  where id = v_proj.cliente_id
    and (proximo_followup_em is null or proximo_followup_em < v_hoje);

  return v_criados;
end;
$$;

grant execute on function public.gerar_pos_venda(uuid) to authenticated;

create or replace function public.projetos_pos_venda_trigger()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if new.status = 'completo' and (tg_op = 'INSERT' or old.status is distinct from 'completo') then
    perform public.gerar_pos_venda(new.id);
  end if;
  return new;
end;
$$;

drop trigger if exists projetos_pos_venda on public.projetos;
create trigger projetos_pos_venda
  after insert or update of status on public.projetos
  for each row execute function public.projetos_pos_venda_trigger();

-- ============================================================================
-- Índices úteis
-- ============================================================================
create index if not exists idx_equipe_empresa on public.equipe (empresa_id);
create index if not exists idx_clientes_empresa on public.clientes (empresa_id);
create index if not exists idx_projetos_empresa on public.projetos (empresa_id);
create index if not exists idx_projetos_cliente on public.projetos (cliente_id);
create index if not exists idx_etapas_projeto on public.etapas (projeto_id);
create index if not exists idx_compras_projeto on public.compras (projeto_id);
create index if not exists idx_projeto_areas_projeto on public.projeto_areas (projeto_id);
create index if not exists idx_projeto_itens_area on public.projeto_itens (area_id);
create index if not exists idx_projeto_itens_projeto on public.projeto_itens (projeto_id);

-- ============================================================================

alter table public.atividades
  add column if not exists previsto_para timestamptz,
  add column if not exists concluida_em timestamptz,
  add column if not exists resultado text,
  add column if not exists negocio_id uuid;

-- Lista completa de tipos (compartilhada entre as frentes do CRM).
alter table public.atividades drop constraint if exists atividades_tipo_check;
alter table public.atividades add constraint atividades_tipo_check
  check (tipo in ('nota', 'ligacao', 'whatsapp', 'visita', 'reuniao', 'email', 'audio', 'tarefa', 'sistema'));

-- negocio_id só vira chave estrangeira quando a tabela de negócios existir
-- (frente A). Rodar este arquivo de novo depois dela liga a FK.
do $$
begin
  if to_regclass('public.negocios') is not null
     and not exists (select 1 from pg_constraint where conname = 'atividades_negocio_id_fkey') then
    alter table public.atividades
      add constraint atividades_negocio_id_fkey
      foreign key (negocio_id) references public.negocios (id) on delete set null;
  end if;
end $$;

create index if not exists idx_atividades_agenda
  on public.atividades (empresa_id, previsto_para)
  where previsto_para is not null and concluida_em is null;

-- Follow-ups marcados à mão antes da agenda (campo do Cliente 360) viram
-- tarefas, para o gatilho abaixo não apagá-los. Só para clientes sem tarefa
-- aberta, então rodar de novo não duplica.
insert into public.atividades (empresa_id, cliente_id, tipo, texto, responsavel_id, previsto_para)
select c.empresa_id, c.id, 'tarefa', 'Follow-up', c.responsavel_id,
       (c.proximo_followup_em::text || ' 09:00 America/Sao_Paulo')::timestamptz
from public.clientes c
where c.proximo_followup_em is not null
  and not exists (
    select 1 from public.atividades a
    where a.cliente_id = c.id and a.previsto_para is not null and a.concluida_em is null
  );

-- Próximo follow-up do cliente = data da tarefa aberta mais próxima
-- (no fuso de Brasília). Sem tarefa aberta, fica sem data.
-- Só roda quando a linha é (ou era) uma tarefa: registrar uma nota não mexe.
create or replace function public.atualizar_followup_cliente()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  alvo uuid;
begin
  if not coalesce(
    (tg_op <> 'INSERT' and old.previsto_para is not null)
    or (tg_op <> 'DELETE' and new.previsto_para is not null),
    false
  ) then
    return null;
  end if;
  foreach alvo in array array[
    case when tg_op <> 'INSERT' then old.cliente_id end,
    case when tg_op <> 'DELETE' then new.cliente_id end
  ] loop
    if alvo is not null then
      update public.clientes c
      set proximo_followup_em = (
        select min((a.previsto_para at time zone 'America/Sao_Paulo')::date)
        from public.atividades a
        where a.cliente_id = alvo and a.previsto_para is not null and a.concluida_em is null
      )
      where c.id = alvo;
    end if;
  end loop;
  return null;
end $$;

drop trigger if exists trg_atividades_followup on public.atividades;
create trigger trg_atividades_followup
  after insert or delete or update of previsto_para, concluida_em, cliente_id
  on public.atividades
  for each row execute function public.atualizar_followup_cliente();
-- ============================================================================
-- CRM — Frente F: arquivos por cliente e obra (Storage, bucket "arquivos")
-- ============================================================================
create table if not exists public.arquivos (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  cliente_id uuid references public.clientes (id) on delete cascade,
  projeto_id uuid references public.projetos (id) on delete cascade,
  nome text not null,
  caminho text not null unique,
  tamanho bigint not null default 0,
  tipo_mime text,
  created_at timestamptz not null default now(),
  check (cliente_id is not null or projeto_id is not null)
);

alter table public.arquivos enable row level security;
grant select, insert, update, delete on public.arquivos to authenticated;

drop policy if exists "arquivos_all_own" on public.arquivos;
create policy "arquivos_all_own" on public.arquivos
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
    and (cliente_id is null or cliente_id in (
      select c.id from public.clientes c
      join public.empresas e on e.id = c.empresa_id
      where e.owner_id = auth.uid()
    ))
    and (projeto_id is null or projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    ))
  );

create index if not exists idx_arquivos_cliente on public.arquivos (cliente_id, created_at desc);
create index if not exists idx_arquivos_projeto on public.arquivos (projeto_id, created_at desc);

-- Bucket privado (20 MB por arquivo). Downloads usam URL assinada.
insert into storage.buckets (id, name, public, file_size_limit)
values ('arquivos', 'arquivos', false, 20971520)
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit;

-- Só a empresa dona mexe na própria pasta (primeiro nível do caminho = empresa_id).
drop policy if exists "arquivos_storage_own" on storage.objects;
create policy "arquivos_storage_own" on storage.objects
  for all to authenticated
  using (
    bucket_id = 'arquivos'
    and (storage.foldername(name))[1] in (
      select id::text from public.empresas where owner_id = auth.uid()
    )
  ) with check (
    bucket_id = 'arquivos'
    and (storage.foldername(name))[1] in (
      select id::text from public.empresas where owner_id = auth.uid()
    )
  );

-- ============================================================================
-- CRM — Agenda, follow-ups e Início (frente B)
-- Atividades ganham prazo (previsto_para), conclusão e resultado, e viram
-- tarefas / próximos passos. O próximo follow-up do cliente passa a ser
-- calculado a partir das tarefas abertas (gatilho abaixo).
-- Pode rodar de novo com segurança.
-- =====================================================================
-- ============================================================================
-- CRM — Frente C: Financeiro (recebimentos)
-- Parcelas que o cliente paga por obra: valor, vencimento, quando foi
-- recebida e a forma. Só controle (sem boleto, nota fiscal ou conciliação).
-- Pode rodar de novo com segurança.
-- ============================================================================

create table if not exists public.recebimentos (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  projeto_id uuid not null references public.projetos (id) on delete cascade,
  cliente_id uuid references public.clientes (id) on delete set null,
  descricao text not null,
  valor numeric(14, 2) not null default 0 check (valor >= 0),
  vencimento date not null default current_date,
  recebido_em date,
  forma text check (forma in ('pix', 'boleto', 'cartao', 'dinheiro', 'transferencia')),
  comprovante_url text,
  ordem int not null default 0,
  created_at timestamptz not null default now()
);

alter table public.recebimentos enable row level security;
grant select, insert, update, delete on public.recebimentos to authenticated;

drop policy if exists "recebimentos_all_own" on public.recebimentos;
create policy "recebimentos_all_own" on public.recebimentos
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
    and projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  );

create index if not exists idx_recebimentos_projeto on public.recebimentos (projeto_id, vencimento);
create index if not exists idx_recebimentos_cliente on public.recebimentos (cliente_id, vencimento);
create index if not exists idx_recebimentos_empresa on public.recebimentos (empresa_id, vencimento);

-- Diário de obra (migration 20261127223000_diario_obra.sql)
create table if not exists public.diario_obra (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  projeto_id uuid not null references public.projetos (id) on delete cascade,
  data date not null,
  clima_manha text check (clima_manha is null or clima_manha in ('sol', 'nublado', 'chuva', 'impraticavel')),
  clima_tarde text check (clima_tarde is null or clima_tarde in ('sol', 'nublado', 'chuva', 'impraticavel')),
  equipe_presente uuid[] not null default '{}',
  atividades text,
  ocorrencias text,
  criado_por uuid default auth.uid(),
  registrado_em timestamptz not null default now(), -- quando foi anotado no aparelho
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_diario_obra_projeto on public.diario_obra (projeto_id, data desc, registrado_em desc);
create index if not exists idx_diario_obra_empresa on public.diario_obra (empresa_id, data desc);

alter table public.diario_obra enable row level security;
grant select, insert, update, delete on public.diario_obra to authenticated;

drop policy if exists "diario_obra_all_own" on public.diario_obra;
create policy "diario_obra_all_own" on public.diario_obra
  for all using (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
  ) with check (
    empresa_id in (select id from public.empresas where owner_id = auth.uid())
    and projeto_id in (
      select p.id from public.projetos p
      join public.empresas e on e.id = p.empresa_id
      where e.owner_id = auth.uid()
    )
  );

-- Mesmo bloqueio por assinatura das outras tabelas com empresa_id.
drop policy if exists "assinatura_vigente" on public.diario_obra;
create policy "assinatura_vigente" on public.diario_obra
  as restrictive for all to authenticated
  using (public.assinatura_vigente(empresa_id))
  with check (public.assinatura_vigente(empresa_id));

create or replace function public.diario_obra_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists diario_obra_updated_at on public.diario_obra;
create trigger diario_obra_updated_at
  before update on public.diario_obra
  for each row execute function public.diario_obra_updated_at();

-- Fotos do diário: ficam na tabela arquivos, ligadas ao registro do dia.
alter table public.arquivos add column if not exists diario_id uuid
  references public.diario_obra (id) on delete cascade;
alter table public.arquivos add column if not exists legenda text;
create index if not exists idx_arquivos_diario on public.arquivos (diario_id) where diario_id is not null;

-- ---------------------------------------------------------------------------
-- Logo da empresa e perfil de quem usa o app (migration 20261128123700)
-- ---------------------------------------------------------------------------
alter table public.empresas add column if not exists logo_caminho text;

-- Um perfil por login. Fica separado da empresa porque, com a equipe entrando
-- no app, cada pessoa tem o próprio nome e a própria foto.
create table if not exists public.perfis (
  user_id uuid primary key references auth.users (id) on delete cascade,
  nome text,
  foto_caminho text,
  updated_at timestamptz not null default now()
);

alter table public.perfis add column if not exists cargo text;

alter table public.perfis enable row level security;

drop policy if exists "perfis_proprio" on public.perfis;
create policy "perfis_proprio" on public.perfis
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant select, insert, update, delete on public.perfis to authenticated;

-- Os arquivos (logo e foto) vão para o bucket privado "arquivos", na pasta
-- da empresa: <empresa_id>/marca/... e <empresa_id>/usuarios/<user_id>/...
-- A política do bucket por empresa já cobre os dois caminhos.

-- ---------------------------------------------------------------------------
-- Equipe com login, papéis e permissões por módulo (migration 20261128150500)
-- ---------------------------------------------------------------------------
-- Equipe com login: pessoas da empresa entram no app com papel e permissões
-- por módulo. Idempotente.
--
-- Papéis:
--   dono    tudo, inclusive assinatura e acessos
--   gestor  tudo, menos assinatura e acessos
--   membro  só o que as permissões dele liberam, módulo a módulo
-- Níveis por módulo: nenhum (0), ver (1), editar (2).
-- Módulos: clientes, negocios, obras, agenda, diario, financeiro, equipe, empresa.
--
-- As políticas antigas (só o dono, owner_id = auth.uid()) continuam. Este
-- arquivo só ACRESCENTA políticas para os membros; a política RESTRICTIVE
-- de assinatura vigente continua valendo para todos.

-- ---------------------------------------------------------------------------
-- Tabela
-- ---------------------------------------------------------------------------
create table if not exists public.empresa_membros (
  id uuid primary key default gen_random_uuid(),
  empresa_id uuid not null references public.empresas (id) on delete cascade,
  user_id uuid references auth.users (id) on delete cascade,
  email text not null,
  papel text not null default 'membro' check (papel in ('dono', 'gestor', 'membro')),
  permissoes jsonb not null default '{}'::jsonb,
  -- Pessoa do cadastro da equipe ligada a este login (opcional).
  equipe_id uuid references public.equipe (id) on delete set null,
  status text not null default 'convidado' check (status in ('convidado', 'ativo', 'suspenso')),
  convidado_por uuid references auth.users (id) on delete set null,
  convidado_em timestamptz not null default now(),
  aceito_em timestamptz,
  created_at timestamptz not null default now(),
  check (email = lower(email))
);

create unique index if not exists empresa_membros_email on public.empresa_membros (empresa_id, email);
create unique index if not exists empresa_membros_usuario on public.empresa_membros (empresa_id, user_id)
  where user_id is not null;
create index if not exists empresa_membros_user on public.empresa_membros (user_id) where user_id is not null;

-- O dono de cada empresa vira membro "dono" (as empresas antigas e as novas).
insert into public.empresa_membros (empresa_id, user_id, email, papel, status, aceito_em)
select e.id, e.owner_id, lower(u.email), 'dono', 'ativo', e.created_at
from public.empresas e
join auth.users u on u.id = e.owner_id
where u.email is not null
on conflict do nothing;

create or replace function public.empresas_registrar_dono()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.empresa_membros (empresa_id, user_id, email, papel, status, aceito_em)
  select new.id, new.owner_id, lower(u.email), 'dono', 'ativo', now()
  from auth.users u
  where u.id = new.owner_id and u.email is not null
  on conflict do nothing;
  return new;
end;
$$;

drop trigger if exists empresas_registrar_dono on public.empresas;
create trigger empresas_registrar_dono
  after insert on public.empresas
  for each row execute function public.empresas_registrar_dono();

-- ---------------------------------------------------------------------------
-- Funções de acesso (security definer: leem empresas e membros sem RLS)
-- ---------------------------------------------------------------------------
create or replace function public.nivel_acesso(p_empresa_id uuid, p_modulo text)
returns integer
language sql
stable
security definer
set search_path = public
as $$
  select case
    when exists (select 1 from public.empresas e where e.id = p_empresa_id and e.owner_id = auth.uid()) then 2
    else coalesce((
      select case
        when m.papel = 'dono' then 2
        when m.papel = 'gestor' then case when p_modulo in ('acessos', 'assinatura') then 0 else 2 end
        else case m.permissoes ->> p_modulo when 'editar' then 2 when 'ver' then 1 else 0 end
      end
      from public.empresa_membros m
      where m.empresa_id = p_empresa_id and m.user_id = auth.uid() and m.status = 'ativo'
    ), 0)
  end;
$$;

create or replace function public.tem_acesso(p_empresa_id uuid, p_modulo text, p_nivel integer default 1)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.nivel_acesso(p_empresa_id, p_modulo) >= p_nivel;
$$;

-- Dono da empresa ou membro ativo (qualquer papel).
create or replace function public.membro_ativo(p_empresa_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.empresas e where e.id = p_empresa_id and e.owner_id = auth.uid())
    or exists (
      select 1 from public.empresa_membros m
      where m.empresa_id = p_empresa_id and m.user_id = auth.uid() and m.status = 'ativo'
    );
$$;

create or replace function public.eh_dono(p_empresa_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.empresas e where e.id = p_empresa_id and e.owner_id = auth.uid())
    or exists (
      select 1 from public.empresa_membros m
      where m.empresa_id = p_empresa_id and m.user_id = auth.uid() and m.status = 'ativo' and m.papel = 'dono'
    );
$$;

-- Converte texto em uuid sem erro (pastas do Storage).
create or replace function public.uuid_ou_nulo(p text)
returns uuid
language plpgsql
immutable
as $$
begin
  return p::uuid;
exception when others then
  return null;
end;
$$;

-- Ao entrar, liga os convites feitos para o e-mail de quem entrou.
create or replace function public.aceitar_convites()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  v_total integer;
begin
  if auth.uid() is null or v_email = '' then
    return 0;
  end if;
  update public.empresa_membros
  set user_id = auth.uid(), status = 'ativo', aceito_em = coalesce(aceito_em, now())
  where email = v_email and status = 'convidado' and (user_id is null or user_id = auth.uid());
  get diagnostics v_total = row_count;
  return v_total;
end;
$$;

revoke all on function public.nivel_acesso(uuid, text) from public, anon;
revoke all on function public.tem_acesso(uuid, text, integer) from public, anon;
revoke all on function public.membro_ativo(uuid) from public, anon;
revoke all on function public.eh_dono(uuid) from public, anon;
revoke all on function public.aceitar_convites() from public, anon;
grant execute on function public.nivel_acesso(uuid, text) to authenticated;
grant execute on function public.tem_acesso(uuid, text, integer) to authenticated;
grant execute on function public.membro_ativo(uuid) to authenticated;
grant execute on function public.eh_dono(uuid) to authenticated;
grant execute on function public.aceitar_convites() to authenticated;

-- ---------------------------------------------------------------------------
-- Políticas da tabela de membros
-- ---------------------------------------------------------------------------
alter table public.empresa_membros enable row level security;
grant select, insert, update, delete on public.empresa_membros to authenticated;

drop policy if exists "empresa_membros_ver" on public.empresa_membros;
create policy "empresa_membros_ver" on public.empresa_membros
  for select to authenticated
  using (user_id = auth.uid() or public.membro_ativo(empresa_id));

-- Só o dono convida, muda papel e permissões e tira acesso. O registro do
-- próprio dono não pode ser mexido por aqui (evita a empresa ficar sem dono).
drop policy if exists "empresa_membros_dono_insere" on public.empresa_membros;
create policy "empresa_membros_dono_insere" on public.empresa_membros
  for insert to authenticated
  with check (public.eh_dono(empresa_id) and papel <> 'dono');

drop policy if exists "empresa_membros_dono_altera" on public.empresa_membros;
create policy "empresa_membros_dono_altera" on public.empresa_membros
  for update to authenticated
  using (public.eh_dono(empresa_id) and papel <> 'dono')
  with check (public.eh_dono(empresa_id) and papel <> 'dono');

drop policy if exists "empresa_membros_dono_remove" on public.empresa_membros;
create policy "empresa_membros_dono_remove" on public.empresa_membros
  for delete to authenticated
  using (public.eh_dono(empresa_id) and papel <> 'dono');

-- ---------------------------------------------------------------------------
-- Políticas para membros nas tabelas da empresa
-- ---------------------------------------------------------------------------
-- (tabela, módulo para ver, módulo para editar). Ver = nível 1; editar = 2.
do $$
declare
  r record;
begin
  for r in
    select * from (values
      ('clientes', 'clientes'),
      ('negocios', 'negocios'),
      ('projetos', 'obras'),
      ('diario_obra', 'diario'),
      ('recebimentos', 'financeiro'),
      ('notas_fiscais', 'financeiro'),
      ('empresa_fiscal', 'financeiro'),
      ('empresa_certificados', 'financeiro'),
      ('pos_venda', 'clientes'),
      ('portal_acessos', 'clientes')
    ) as t (tabela, modulo)
  loop
    execute format('drop policy if exists %I on public.%I', r.tabela || '_membros_ver', r.tabela);
    execute format(
      'create policy %I on public.%I for select to authenticated using (public.tem_acesso(empresa_id, %L, 1))',
      r.tabela || '_membros_ver', r.tabela, r.modulo
    );
    execute format('drop policy if exists %I on public.%I', r.tabela || '_membros_editar', r.tabela);
    execute format(
      'create policy %I on public.%I for all to authenticated using (public.tem_acesso(empresa_id, %L, 2)) with check (public.tem_acesso(empresa_id, %L, 2))',
      r.tabela || '_membros_editar', r.tabela, r.modulo, r.modulo
    );
  end loop;
end;
$$;

-- Diário: quem vê obras também lê o diário delas.
drop policy if exists "diario_obra_membros_obras" on public.diario_obra;
create policy "diario_obra_membros_obras" on public.diario_obra
  for select to authenticated
  using (public.tem_acesso(empresa_id, 'obras', 1));

-- Tarefas e contatos: são da Agenda e do Cliente.
drop policy if exists "atividades_membros_ver" on public.atividades;
create policy "atividades_membros_ver" on public.atividades
  for select to authenticated
  using (public.tem_acesso(empresa_id, 'agenda', 1) or public.tem_acesso(empresa_id, 'clientes', 1));
drop policy if exists "atividades_membros_editar" on public.atividades;
create policy "atividades_membros_editar" on public.atividades
  for all to authenticated
  using (public.tem_acesso(empresa_id, 'agenda', 2) or public.tem_acesso(empresa_id, 'clientes', 2))
  with check (public.tem_acesso(empresa_id, 'agenda', 2) or public.tem_acesso(empresa_id, 'clientes', 2));

-- Equipe, preços e configurações: todo membro lê (aparecem em listas e no
-- orçamento); edita quem tem o módulo.
do $$
declare
  r record;
begin
  for r in
    select * from (values
      ('equipe', 'equipe'),
      ('precos_servicos', 'empresa'),
      ('empresa_ia_config', 'empresa')
    ) as t (tabela, modulo)
  loop
    execute format('drop policy if exists %I on public.%I', r.tabela || '_membros_ver', r.tabela);
    execute format(
      'create policy %I on public.%I for select to authenticated using (public.membro_ativo(empresa_id))',
      r.tabela || '_membros_ver', r.tabela
    );
    execute format('drop policy if exists %I on public.%I', r.tabela || '_membros_editar', r.tabela);
    execute format(
      'create policy %I on public.%I for all to authenticated using (public.tem_acesso(empresa_id, %L, 2)) with check (public.tem_acesso(empresa_id, %L, 2))',
      r.tabela || '_membros_editar', r.tabela, r.modulo, r.modulo
    );
  end loop;
end;
$$;

-- Arquivos: todo membro vê; envia quem edita clientes, obras ou diário.
drop policy if exists "arquivos_membros_ver" on public.arquivos;
create policy "arquivos_membros_ver" on public.arquivos
  for select to authenticated
  using (public.membro_ativo(empresa_id));
drop policy if exists "arquivos_membros_editar" on public.arquivos;
create policy "arquivos_membros_editar" on public.arquivos
  for all to authenticated
  using (
    public.tem_acesso(empresa_id, 'clientes', 2) or public.tem_acesso(empresa_id, 'obras', 2)
    or public.tem_acesso(empresa_id, 'diario', 2)
  )
  with check (
    public.tem_acesso(empresa_id, 'clientes', 2) or public.tem_acesso(empresa_id, 'obras', 2)
    or public.tem_acesso(empresa_id, 'diario', 2)
  );

-- Assinatura e IA: todo membro lê (o app checa se a assinatura vale).
drop policy if exists "assinaturas_membros_ver" on public.assinaturas;
create policy "assinaturas_membros_ver" on public.assinaturas
  for select to authenticated using (public.membro_ativo(empresa_id));
drop policy if exists "ia_carteira_membros_ver" on public.ia_carteira;
create policy "ia_carteira_membros_ver" on public.ia_carteira
  for select to authenticated using (public.membro_ativo(empresa_id));
drop policy if exists "ia_extrato_membros_ver" on public.ia_extrato;
create policy "ia_extrato_membros_ver" on public.ia_extrato
  for select to authenticated using (public.membro_ativo(empresa_id));

-- Conversas com o assistente: cada um as suas, na empresa de que é membro.
drop policy if exists "assistente_conversas_membros" on public.assistente_conversas;
create policy "assistente_conversas_membros" on public.assistente_conversas
  for all to authenticated
  using (usuario_id = auth.uid() and public.membro_ativo(empresa_id))
  with check (usuario_id = auth.uid() and public.membro_ativo(empresa_id));

-- A empresa: membro lê; edita quem tem o módulo Empresa.
drop policy if exists "empresas_membros_ver" on public.empresas;
create policy "empresas_membros_ver" on public.empresas
  for select to authenticated using (public.membro_ativo(id));
drop policy if exists "empresas_membros_editar" on public.empresas;
create policy "empresas_membros_editar" on public.empresas
  for update to authenticated
  using (public.tem_acesso(id, 'empresa', 2))
  with check (public.tem_acesso(id, 'empresa', 2));

-- Tabelas sem empresa_id: seguem a obra (ou o negócio).
drop policy if exists "etapas_membros_ver" on public.etapas;
create policy "etapas_membros_ver" on public.etapas
  for select to authenticated
  using (exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'obras', 1)));
drop policy if exists "etapas_membros_editar" on public.etapas;
create policy "etapas_membros_editar" on public.etapas
  for all to authenticated
  using (exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'obras', 2)))
  with check (exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'obras', 2)));

-- Compras são custo da obra: entram no financeiro.
drop policy if exists "compras_membros_ver" on public.compras;
create policy "compras_membros_ver" on public.compras
  for select to authenticated
  using (exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'financeiro', 1)));
drop policy if exists "compras_membros_editar" on public.compras;
create policy "compras_membros_editar" on public.compras
  for all to authenticated
  using (exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'financeiro', 2)))
  with check (exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'financeiro', 2)));

do $$
declare
  t text;
begin
  foreach t in array array['projeto_areas', 'projeto_itens'] loop
    execute format('drop policy if exists %I on public.%I', t || '_membros_ver', t);
    execute format($f$
      create policy %I on public.%I for select to authenticated using (
        exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'obras', 1))
        or exists (select 1 from public.negocios n where n.id = negocio_id and public.tem_acesso(n.empresa_id, 'negocios', 1))
      )$f$, t || '_membros_ver', t);
    execute format('drop policy if exists %I on public.%I', t || '_membros_editar', t);
    execute format($f$
      create policy %I on public.%I for all to authenticated
      using (
        exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'obras', 2))
        or exists (select 1 from public.negocios n where n.id = negocio_id and public.tem_acesso(n.empresa_id, 'negocios', 2))
      )
      with check (
        (projeto_id is null or exists (select 1 from public.projetos p where p.id = projeto_id and public.tem_acesso(p.empresa_id, 'obras', 2)))
        and (negocio_id is null or exists (select 1 from public.negocios n where n.id = negocio_id and public.tem_acesso(n.empresa_id, 'negocios', 2)))
      )$f$, t || '_membros_editar', t);
  end loop;
end;
$$;

-- Perfis: colegas da mesma empresa veem nome e foto uns dos outros.
drop policy if exists "perfis_colegas" on public.perfis;
create policy "perfis_colegas" on public.perfis
  for select to authenticated
  using (exists (
    select 1 from public.empresa_membros m
    where m.user_id = perfis.user_id and m.status = 'ativo' and public.membro_ativo(m.empresa_id)
  ));

-- Storage (bucket "arquivos", pasta = empresa): membro lê; envia quem edita
-- clientes, obras ou diário. A própria foto vai na pasta usuarios/<id>.
drop policy if exists "arquivos_storage_membros_ver" on storage.objects;
create policy "arquivos_storage_membros_ver" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'arquivos'
    and public.membro_ativo(public.uuid_ou_nulo((storage.foldername(name))[1]))
  );
drop policy if exists "arquivos_storage_membros_editar" on storage.objects;
create policy "arquivos_storage_membros_editar" on storage.objects
  for all to authenticated
  using (
    bucket_id = 'arquivos'
    and (
      public.tem_acesso(public.uuid_ou_nulo((storage.foldername(name))[1]), 'clientes', 2)
      or public.tem_acesso(public.uuid_ou_nulo((storage.foldername(name))[1]), 'obras', 2)
      or public.tem_acesso(public.uuid_ou_nulo((storage.foldername(name))[1]), 'diario', 2)
      or public.tem_acesso(public.uuid_ou_nulo((storage.foldername(name))[1]), 'empresa', 2)
      or (
        (storage.foldername(name))[2] = 'usuarios'
        and (storage.foldername(name))[3] = auth.uid()::text
        and public.membro_ativo(public.uuid_ou_nulo((storage.foldername(name))[1]))
      )
    )
  )
  with check (
    bucket_id = 'arquivos'
    and (
      public.tem_acesso(public.uuid_ou_nulo((storage.foldername(name))[1]), 'clientes', 2)
      or public.tem_acesso(public.uuid_ou_nulo((storage.foldername(name))[1]), 'obras', 2)
      or public.tem_acesso(public.uuid_ou_nulo((storage.foldername(name))[1]), 'diario', 2)
      or public.tem_acesso(public.uuid_ou_nulo((storage.foldername(name))[1]), 'empresa', 2)
      or (
        (storage.foldername(name))[2] = 'usuarios'
        and (storage.foldername(name))[3] = auth.uid()::text
        and public.membro_ativo(public.uuid_ou_nulo((storage.foldername(name))[1]))
      )
    )
  );

-- ---------------------------------------------------------------------------
-- Funções que checavam só o dono passam a aceitar membros
-- ---------------------------------------------------------------------------
do $$
declare
  f record;
  novo text;
begin
  for f in
    select p.oid, pg_get_functiondef(p.oid) as def
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('ia_reservar', 'ia_acertar', 'portal_gerar_acesso')
  loop
    novo := replace(
      f.def,
      'select 1 from public.empresas where id = p_empresa_id and owner_id = auth.uid()',
      'select 1 where public.membro_ativo(p_empresa_id)'
    );
    novo := replace(novo, 'e.owner_id = auth.uid()', 'public.tem_acesso(e.id, ''clientes'', 2)');
    if novo <> f.def then
      execute novo;
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Logins incluídos em cada plano (o admin master muda em /admin)
-- ---------------------------------------------------------------------------
alter table public.plataforma_planos add column if not exists usuarios_escritorio integer;
alter table public.plataforma_planos add column if not exists usuarios_campo integer;
update public.plataforma_planos set usuarios_escritorio = 1, usuarios_campo = 2
  where id = 'autonomo' and usuarios_escritorio is null;
update public.plataforma_planos set usuarios_escritorio = 5
  where id = 'equipe' and usuarios_escritorio is null;
update public.plataforma_planos set usuarios_escritorio = 15
  where id = 'empresa' and usuarios_escritorio is null;

-- =====================================================================
-- 20261130021500_pedidos_acesso.sql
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
