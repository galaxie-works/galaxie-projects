-- Cargo ou profissão de quem usa o app (aparece embaixo do nome).
alter table public.perfis add column if not exists cargo text;
