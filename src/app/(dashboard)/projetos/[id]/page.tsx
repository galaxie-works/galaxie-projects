import { notFound, redirect } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'
import { projetoAtrasado } from '@/lib/status'
import { ProjetoAbas } from '@/components/projetos/projeto-abas'
import { ProjetoCabecalho } from '@/components/projetos/projeto-cabecalho'
import { carregarOrcamento, carregarPrecos } from '@/components/orcamento/dados'
import { hojeISO } from '@/lib/crm'
import { SELECT_POS_VENDA } from '@/lib/pos-venda'
import { emiteNotaFiscal, type TipoPessoa } from '@/lib/assinatura'
import type { Cliente, Compra, Etapa, MembroEquipe, PosVenda, Projeto, Recebimento } from '@/types'
import { exigirAcesso } from '@/lib/acesso'

export default async function ProjetoDetalhePage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>
  searchParams: Promise<{ aba?: string }>
}) {
  const { id } = await params
  const { aba } = await searchParams
  const supabase = await createClient()
  const {
    data: { user },
  } = await supabase.auth.getUser()
  if (!user) redirect('/login')
  const { acesso } = await exigirAcesso('obras')

  const { data: projeto } = await supabase
    .from('projetos')
    .select('*, clientes(nome)')
    .eq('id', id)
    .maybeSingle()

  if (!projeto) notFound()

  const [
    { data: etapas },
    { data: compras },
    { data: equipe },
    { data: clientes },
    { data: empresa },
    areas,
    precos,
    recebimentosRes,
    posVendaRes,
  ] = await Promise.all([
      // Com a contagem de fotos; antes da migration de fotos por etapa, sem ela.
      supabase
        .from('etapas')
        .select('*, equipe(nome), arquivos(count)')
        .eq('projeto_id', id)
        .order('ordem')
        .then((r) =>
          r.error ? supabase.from('etapas').select('*, equipe(nome)').eq('projeto_id', id).order('ordem') : r
        ),
      supabase
        .from('compras')
        .select('*, equipe(nome)')
        .eq('projeto_id', id)
        .order('created_at', { ascending: false }),
      supabase.from('equipe').select('*').eq('empresa_id', projeto.empresa_id).order('nome'),
      supabase.from('clientes').select('*').eq('empresa_id', projeto.empresa_id).order('nome'),
      supabase.from('empresas').select('*').eq('id', projeto.empresa_id).maybeSingle(),
      carregarOrcamento(supabase, id),
      carregarPrecos(supabase, projeto.empresa_id),
      supabase
        .from('recebimentos')
        .select('*')
        .eq('projeto_id', id)
        .order('vencimento')
        .order('ordem'),
      supabase.from('pos_venda').select(SELECT_POS_VENDA).eq('projeto_id', id).order('vence_em'),
    ])
  const verFinanceiro = acesso.pode('financeiro')
  const editarObra = acesso.pode('obras', 'editar')
  // Antes de rodar o SQL do financeiro a tabela não existe: a aba avisa.
  const financeiroDisponivel = !recebimentosRes.error
  const temItens = areas.some((a) => a.itens.length > 0)

  const p = projeto as Projeto
  const hoje = new Date().toISOString().slice(0, 10)
  // Remonta os blocos quando os dados do servidor mudam (após salvar/refresh).
  const versao = [p.status, p.nome, p.percentual_conclusao, p.orcamento_total, p.data_inicio, p.data_prazo].join('|')

  return (
    <div className="flex flex-col gap-6 p-4 md:p-6">
      <ProjetoCabecalho
        key={`cabecalho-${versao}`}
        projeto={p}
        clientes={(clientes as Cliente[]) ?? []}
        atrasado={projetoAtrasado(p)}
        totalCalculado={temItens}
        podeEditar={editarObra}
        verCliente={acesso.pode('clientes')}
      />
      <ProjetoAbas
        key={`abas-${p.id}`}
        projeto={p}
        etapasIniciais={(etapas as Etapa[]) ?? []}
        comprasIniciais={(compras as Compra[]) ?? []}
        equipe={(equipe as MembroEquipe[]) ?? []}
        hoje={hoje}
        areasIniciais={areas}
        servicosEmpresa={(empresa?.servicos as string[]) ?? []}
        precos={precos}
        recebimentosIniciais={financeiroDisponivel ? ((recebimentosRes.data as Recebimento[]) ?? []) : []}
        financeiroDisponivel={financeiroDisponivel}
        verFinanceiro={verFinanceiro}
        posVenda={posVendaRes.error ? [] : ((posVendaRes.data as PosVenda[] | null) ?? [])}
        posVendaDisponivel={!posVendaRes.error}
        cliente={(clientes as Cliente[] | null)?.find((c) => c.id === p.cliente_id) ?? null}
        linkGoogle={(empresa?.link_avaliacao_google as string | null | undefined) ?? null}
        emiteNota={emiteNotaFiscal(empresa?.tipo_pessoa as TipoPessoa | undefined)}
        hojeBrasil={hojeISO()}
        abaInicial={aba}
        acesso={{ editarObra, verDiario: acesso.pode('diario'), verClientes: acesso.pode('clientes') }}
      />
    </div>
  )
}
