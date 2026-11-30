-- ============================================================================
-- Localidade da obra: endereço livre e a cidade escolhida na busca (com
-- coordenadas), usada pela previsão do tempo do Início para avisar de chuva
-- na cidade de cada obra. Pode rodar de novo com segurança.
-- ============================================================================

alter table public.projetos add column if not exists endereco text;
alter table public.projetos add column if not exists cidade text;
alter table public.projetos add column if not exists uf text;
alter table public.projetos add column if not exists latitude double precision;
alter table public.projetos add column if not exists longitude double precision;

-- As políticas de projetos já cobrem as colunas novas.
