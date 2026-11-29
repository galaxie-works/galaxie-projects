-- Acompanhamento da obra por etapa: detalhes do que foi feito, progresso,
-- início e fotos. As fotos vão para o bucket privado "arquivos" já
-- compactadas em WebP no navegador, e entram na tabela arquivos com etapa_id
-- (aparecem também na aba Arquivos da obra). Idempotente.

alter table public.etapas add column if not exists detalhes text;
alter table public.etapas add column if not exists progresso smallint;
alter table public.etapas add column if not exists data_inicio date;
alter table public.etapas add column if not exists atualizado_em timestamptz;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'etapas_progresso_faixa'
  ) then
    alter table public.etapas add constraint etapas_progresso_faixa
      check (progresso is null or (progresso between 0 and 100));
  end if;
end;
$$;

alter table public.arquivos add column if not exists etapa_id uuid
  references public.etapas (id) on delete cascade;
create index if not exists idx_arquivos_etapa on public.arquivos (etapa_id) where etapa_id is not null;
