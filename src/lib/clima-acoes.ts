'use server'

import { revalidatePath } from 'next/cache'
import { carregarSessao } from '@/lib/acesso'
import { createClient } from '@/lib/supabase/server'
import { buscarCidades, type CidadeClima } from '@/lib/clima'

export async function procurarCidades(termo: string): Promise<CidadeClima[]> {
  if (typeof termo !== 'string') return []
  const sessao = await carregarSessao()
  if (sessao.situacao !== 'ok') return []
  return buscarCidades(termo.slice(0, 80))
}

/** A cidade da previsão é um dado da empresa: só quem edita Empresa troca. */
export async function salvarCidadeClima(
  cidade: CidadeClima
): Promise<{ ok: true } | { ok: false; erro: string }> {
  const sessao = await carregarSessao()
  if (sessao.situacao !== 'ok') return { ok: false, erro: 'Sessão expirada. Entre de novo.' }
  if (!sessao.acesso.pode('empresa', 'editar')) {
    return { ok: false, erro: 'Só quem edita os dados da empresa pode trocar a cidade.' }
  }
  const { nome, uf, latitude, longitude } = cidade ?? {}
  if (
    typeof nome !== 'string' ||
    !nome.trim() ||
    nome.length > 120 ||
    typeof latitude !== 'number' ||
    typeof longitude !== 'number' ||
    Math.abs(latitude) > 90 ||
    Math.abs(longitude) > 180
  ) {
    return { ok: false, erro: 'Cidade inválida.' }
  }

  const supabase = await createClient()
  const { data, error } = await supabase
    .from('empresas')
    .update({
      clima_cidade: nome.trim(),
      clima_uf: typeof uf === 'string' ? uf.slice(0, 2).toUpperCase() : null,
      clima_latitude: latitude,
      clima_longitude: longitude,
    })
    .eq('id', sessao.empresaId)
    .select('id')
  if (error) return { ok: false, erro: error.message }
  // A política do banco pode recusar em silêncio (0 linhas): não fingir que salvou.
  if (!data || data.length === 0) return { ok: false, erro: 'Sem permissão para trocar a cidade.' }

  revalidatePath('/inicio')
  return { ok: true }
}
