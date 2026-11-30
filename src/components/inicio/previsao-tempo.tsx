import { Suspense } from 'react'
import { Skeleton } from '@/components/ui/skeleton'
import { createClient } from '@/lib/supabase/server'
import { buscarCidades, buscarPrevisao, type CidadeClima } from '@/lib/clima'
import { carregarSessao } from '@/lib/acesso'
import { hojeISO } from '@/lib/crm'
import { cn } from '@/lib/utils'
import {
  PrevisaoTempoPainel,
  type LocalidadePrevisao,
  type ObraNaChuva,
} from '@/components/inicio/previsao-tempo-painel'

/** Até quantas cidades diferentes o Início consulta de uma vez. */
const MAX_LOCALIDADES = 6

/**
 * Previsão do tempo do Início. Segue a cidade de cada obra em execução ou em
 * planejamento; obras sem cidade usam a cidade da empresa (escolhida no
 * próprio widget, ou a dos dados fiscais). Avisa as obras que pegam chuva.
 */
export function PrevisaoTempo({ empresaId, className }: { empresaId: string; className?: string }) {
  return (
    <Suspense fallback={<Skeleton className={cn('h-36 rounded-xl', className)} />}>
      <Conteudo empresaId={empresaId} className={className} />
    </Suspense>
  )
}

type ProjetoClima = {
  id: string
  nome: string
  status: string
  data_inicio: string | null
  cidade: string | null
  uf: string | null
  latitude: number | null
  longitude: number | null
}

const rotuloDe = (c: CidadeClima) => (c.uf ? `${c.nome}, ${c.uf}` : c.nome)
// Duas casas (~1 km) juntam obras da mesma cidade numa consulta só.
const chaveDe = (c: CidadeClima) => `${c.latitude.toFixed(2)},${c.longitude.toFixed(2)}`

async function Conteudo({ empresaId, className }: { empresaId: string; className?: string }) {
  const supabase = await createClient()
  const hoje = hojeISO()
  const sessao = await carregarSessao()
  const podeTrocar = sessao.situacao === 'ok' && sessao.acesso.pode('empresa', 'editar')

  const [{ data: empresa }, { data: fiscal }, projetosR] = await Promise.all([
    supabase
      .from('empresas')
      .select('clima_cidade, clima_uf, clima_latitude, clima_longitude')
      .eq('id', empresaId)
      .maybeSingle(),
    supabase.from('empresa_fiscal').select('cidade, uf').eq('empresa_id', empresaId).maybeSingle(),
    supabase
      .from('projetos')
      .select('id, nome, status, data_inicio, cidade, uf, latitude, longitude')
      .eq('empresa_id', empresaId)
      .in('status', ['em_execucao', 'planejamento']),
  ])
  // Antes da migration da localidade, a consulta sem as colunas novas.
  const projetos = (
    projetosR.error
      ? (
          await supabase
            .from('projetos')
            .select('id, nome, status, data_inicio')
            .eq('empresa_id', empresaId)
            .in('status', ['em_execucao', 'planejamento'])
        ).data
      : projetosR.data
  ) as ProjetoClima[] | null

  let base: CidadeClima | null = null
  if (empresa?.clima_cidade && empresa.clima_latitude != null && empresa.clima_longitude != null) {
    base = {
      nome: empresa.clima_cidade,
      uf: empresa.clima_uf,
      latitude: empresa.clima_latitude,
      longitude: empresa.clima_longitude,
    }
  } else if (fiscal?.cidade) {
    const achadas = await buscarCidades(fiscal.uf ? `${fiscal.cidade}, ${fiscal.uf}` : fiscal.cidade)
    base = achadas[0] ?? null
  }

  // Agrupa as obras por cidade; sem cidade, a obra fica na cidade da empresa.
  const grupos = new Map<string, { cidade: CidadeClima; obras: ProjetoClima[]; daEmpresa: boolean }>()
  const chaveBase = base ? chaveDe(base) : null
  if (base && chaveBase) grupos.set(chaveBase, { cidade: base, obras: [], daEmpresa: true })
  for (const p of projetos ?? []) {
    const propria =
      p.cidade && p.latitude != null && p.longitude != null
        ? { nome: p.cidade, uf: p.uf, latitude: p.latitude, longitude: p.longitude }
        : null
    const cidade = propria ?? base
    if (!cidade) continue
    const chave = chaveDe(cidade)
    const grupo = grupos.get(chave) ?? { cidade, obras: [], daEmpresa: false }
    grupo.obras.push(p)
    grupos.set(chave, grupo)
  }

  // Mais obras primeiro; a cidade da empresa sem obras vai para o fim.
  const escolhidos = [...grupos.entries()]
    .sort(([, a], [, b]) => b.obras.length - a.obras.length || Number(b.daEmpresa) - Number(a.daEmpresa))
    .slice(0, MAX_LOCALIDADES)

  const previsoes = await Promise.all(
    escolhidos.map(([, g]) => buscarPrevisao(g.cidade.latitude, g.cidade.longitude))
  )

  const localidades: LocalidadePrevisao[] = []
  const obras: ObraNaChuva[] = []
  escolhidos.forEach(([chave, g], i) => {
    const previsao = previsoes[i]
    localidades.push({
      chave,
      rotulo: rotuloDe(g.cidade),
      previsao,
      totalObras: g.obras.length,
      daEmpresa: g.daEmpresa,
    })
    const diasChuva = previsao?.dias.filter((d) => d.risco === 'chuva').map((d) => d.data) ?? []
    if (diasChuva.length === 0) return
    for (const p of g.obras) {
      if (p.status === 'em_execucao') {
        obras.push({ id: p.id, nome: p.nome, cidade: rotuloDe(g.cidade), motivo: 'execucao', dias: diasChuva })
      } else if (p.data_inicio && diasChuva.includes(p.data_inicio.slice(0, 10))) {
        obras.push({
          id: p.id,
          nome: p.nome,
          cidade: rotuloDe(g.cidade),
          motivo: 'inicio',
          dias: [p.data_inicio.slice(0, 10)],
        })
      }
    }
  })

  return (
    <PrevisaoTempoPainel
      localidades={localidades}
      hoje={hoje}
      obras={obras}
      podeTrocar={podeTrocar}
      temCidadeEmpresa={Boolean(base)}
      className={className}
    />
  )
}
