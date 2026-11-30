'use server'

import { revalidatePath } from 'next/cache'
import { createClient } from '@/lib/supabase/server'
import { carregarSessao, MODULOS, type Modulo } from '@/lib/acesso'

export type MotivoPedido = 'assistente' | 'modulo'
type Resultado = { ok: true; mensagem: string } | { ok: false; erro: string }

/** Quem não pode mudar algo pede ao dono. Pedir de novo não duplica. */
export async function pedirAcessoAcao(motivo: MotivoPedido, modulo?: Modulo): Promise<Resultado> {
  const s = await carregarSessao()
  if (s.situacao !== 'ok') return { ok: false, erro: 'Entre de novo para pedir acesso.' }
  if (motivo !== 'assistente' && motivo !== 'modulo') return { ok: false, erro: 'Pedido inválido.' }
  if (motivo === 'modulo' && !MODULOS.some((m) => m.id === modulo)) return { ok: false, erro: 'Módulo inválido.' }
  if (s.acesso.papel === 'dono') return { ok: false, erro: 'Você é o dono: já pode mudar isso.' }

  const supabase = await createClient()
  const { error } = await supabase.from('pedidos_acesso').insert({
    empresa_id: s.empresaId,
    motivo,
    modulo: motivo === 'modulo' ? modulo : null,
  })
  // Já havia um pedido aberto igual: para quem pediu, é o mesmo resultado.
  if (error && error.code !== '23505') return { ok: false, erro: `Não foi possível enviar o pedido: ${error.message}` }
  revalidatePath('/acessos')
  revalidatePath('/inicio')
  return { ok: true, mensagem: 'Pedido enviado. O dono da empresa vê o pedido no app.' }
}

export async function resolverPedidoAcao(id: string): Promise<Resultado> {
  const s = await carregarSessao()
  if (s.situacao !== 'ok' || !s.acesso.pode('acessos')) return { ok: false, erro: 'Só o dono resolve pedidos.' }
  const supabase = await createClient()
  const { data, error } = await supabase
    .from('pedidos_acesso')
    .update({ status: 'resolvido', resolvido_em: new Date().toISOString() })
    .eq('id', id)
    .eq('empresa_id', s.empresaId)
    .select('id')
  if (error) return { ok: false, erro: error.message }
  if (!data?.length) return { ok: false, erro: 'Pedido não encontrado.' }
  revalidatePath('/acessos')
  revalidatePath('/inicio')
  return { ok: true, mensagem: 'Pedido marcado como resolvido.' }
}
