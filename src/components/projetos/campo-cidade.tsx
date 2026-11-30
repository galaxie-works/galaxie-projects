'use client'

import { useEffect, useState } from 'react'
import {
  Combobox,
  ComboboxContent,
  ComboboxEmpty,
  ComboboxInput,
  ComboboxItem,
  ComboboxList,
} from '@/components/ui/combobox'
import type { CidadeClima } from '@/lib/clima'
import { procurarCidades } from '@/lib/clima-acoes'

function rotulo(c: CidadeClima) {
  return c.uf ? `${c.nome}, ${c.uf}` : c.nome
}

function mesmaCidade(a: CidadeClima, b: CidadeClima) {
  return a.latitude === b.latitude && a.longitude === b.longitude
}

/**
 * Cidade da obra, buscada pelo nome (mesma busca da previsão do tempo).
 * Guarda as coordenadas para a previsão seguir a cidade de cada obra.
 */
export function CampoCidade({
  id,
  valor,
  onChange,
}: {
  id?: string
  valor: CidadeClima | null
  onChange: (cidade: CidadeClima | null) => void
}) {
  const [texto, setTexto] = useState(valor ? rotulo(valor) : '')
  const [resultado, setResultado] = useState<{ termo: string; cidades: CidadeClima[] } | null>(null)

  const termo = texto.trim()
  // Com a cidade escolhida, o texto do campo é o próprio rótulo: não busca.
  const buscar = termo.length >= 2 && !(valor && rotulo(valor) === termo)
  const buscando = buscar && resultado?.termo !== termo

  useEffect(() => {
    if (!buscar) return
    let cancelado = false
    const t = setTimeout(async () => {
      const cidades = await procurarCidades(termo)
      if (!cancelado) setResultado({ termo, cidades })
    }, 300)
    return () => {
      cancelado = true
      clearTimeout(t)
    }
  }, [buscar, termo])

  const achadas = buscar && resultado?.termo === termo ? resultado.cidades : []
  const itens = valor && !achadas.some((c) => mesmaCidade(c, valor)) ? [valor, ...achadas] : achadas

  return (
    <Combobox
      items={itens}
      value={valor}
      filter={null}
      inputValue={texto}
      onInputValueChange={(v) => {
        setTexto(v)
        if (!v.trim()) onChange(null)
      }}
      onValueChange={(v) => {
        const c = (v as CidadeClima | null) ?? null
        onChange(c)
        if (c) setTexto(rotulo(c))
      }}
      itemToStringLabel={(c) => rotulo(c as CidadeClima)}
      isItemEqualToValue={(a, b) => mesmaCidade(a as CidadeClima, b as CidadeClima)}
    >
      <ComboboxInput id={id} placeholder="Buscar cidade" className="w-full" showTrigger={false} showClear={!!valor} />
      <ComboboxContent>
        <ComboboxEmpty>
          {termo.length < 2 ? 'Digite o nome da cidade.' : buscando ? 'Procurando…' : 'Nenhuma cidade encontrada.'}
        </ComboboxEmpty>
        <ComboboxList>
          {(c: CidadeClima) => (
            <ComboboxItem key={`${c.latitude},${c.longitude}`} value={c}>
              {c.nome}
              {c.uf && <span className="text-muted-foreground">{c.uf}</span>}
            </ComboboxItem>
          )}
        </ComboboxList>
      </ComboboxContent>
    </Combobox>
  )
}
