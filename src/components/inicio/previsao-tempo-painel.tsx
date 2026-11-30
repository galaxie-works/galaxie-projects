'use client'

import { useState } from 'react'
import Link from 'next/link'
import {
  CloudDrizzleIcon,
  CloudFogIcon,
  CloudIcon,
  CloudLightningIcon,
  CloudOffIcon,
  CloudRainIcon,
  CloudSunIcon,
  SnowflakeIcon,
  SunIcon,
  UmbrellaIcon,
  type LucideIcon,
} from 'lucide-react'
import { Alert, AlertDescription, AlertTitle } from '@/components/reui/alert'
import { Frame, FramePanel } from '@/components/reui/frame'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { EscolherCidade } from '@/components/inicio/escolher-cidade'
import { rotuloDiaCurto, type DiaPrevisao, type Previsao, type TipoTempo } from '@/lib/clima'
import { cn } from '@/lib/utils'

const ICONE: Record<TipoTempo, LucideIcon> = {
  sol: SunIcon,
  'poucas-nuvens': CloudSunIcon,
  nublado: CloudIcon,
  neblina: CloudFogIcon,
  garoa: CloudDrizzleIcon,
  chuva: CloudRainIcon,
  temporal: CloudLightningIcon,
  neve: SnowflakeIcon,
}

export interface ObraNaChuva {
  id: string
  nome: string
  /** Cidade usada na previsão da obra. */
  cidade: string
  /** 'execucao' = já em andamento; 'inicio' = início marcado num dia de chuva. */
  motivo: 'execucao' | 'inicio'
  /** Dias de chuva que pegam a obra ('YYYY-MM-DD'). */
  dias: string[]
}

export interface LocalidadePrevisao {
  chave: string
  rotulo: string
  previsao: Previsao | null
  totalObras: number
  /** Cidade da empresa (vale para as obras sem cidade). */
  daEmpresa: boolean
}

interface Props {
  localidades: LocalidadePrevisao[]
  hoje: string
  obras: ObraNaChuva[]
  /** Só quem edita Empresa troca a cidade da empresa. */
  podeTrocar: boolean
  temCidadeEmpresa: boolean
  className?: string
}

function tituloChuva(dias: DiaPrevisao[], total: number, hoje: string): string {
  if (dias.length > 3) return `Chuva em ${dias.length} dos próximos ${total} dias`
  return `Chuva prevista ${listaDias(dias, hoje)}`
}

function listaDias(dias: DiaPrevisao[], hoje: string): string {
  const nomes = dias.map((d) => rotuloDiaCurto(d.data, hoje).toLowerCase())
  if (nomes.length <= 1) return nomes.join('')
  return `${nomes.slice(0, -1).join(', ')} e ${nomes.at(-1)}`
}

function DiaColuna({ dia, hoje }: { dia: DiaPrevisao; hoje: string }) {
  const Icone = ICONE[dia.tipo]
  return (
    <li
      className={cn(
        'flex min-w-0 flex-col items-center gap-1 rounded-md px-0.5 py-1.5',
        dia.risco === 'chuva' && 'bg-info/8'
      )}
      title={[dia.descricao, dia.chanceChuva !== null && `${dia.chanceChuva}% de chance de chuva`, dia.chuvaMm > 0 && `${dia.chuvaMm} mm`].filter(Boolean).join(', ')}
    >
      <span className={cn('text-xs text-muted-foreground', dia.data === hoje && 'font-medium text-foreground')}>
        {rotuloDiaCurto(dia.data, hoje)}
      </span>
      <Icone
        className={cn('size-5', dia.risco === 'seco' ? 'text-muted-foreground' : 'text-info')}
        aria-label={dia.descricao}
      />
      <span className="text-xs font-medium tabular-nums">
        {dia.maxima}°<span className="text-muted-foreground font-normal"> {dia.minima}°</span>
      </span>
      <span
        className={cn(
          'flex items-center gap-0.5 text-xs tabular-nums',
          dia.risco === 'seco' ? 'text-muted-foreground' : 'text-info'
        )}
      >
        <UmbrellaIcon className="hidden size-3 sm:block" aria-hidden />
        {dia.chanceChuva !== null ? `${dia.chanceChuva}%` : `${String(dia.chuvaMm).replace('.', ',')} mm`}
      </span>
    </li>
  )
}

function obrasNoTexto(n: number) {
  return n === 1 ? '1 obra' : `${n} obras`
}

/** Previsão de 7 dias por cidade das obras, com aviso de chuva em cada obra. */
export function PrevisaoTempoPainel({ localidades, hoje, obras, podeTrocar, temCidadeEmpresa, className }: Props) {
  const [chave, setChave] = useState(localidades[0]?.chave ?? '')
  const atual = localidades.find((l) => l.chave === chave) ?? localidades[0]

  if (!atual) {
    return (
      <Frame spacing="default" className={cn('min-w-0', className)}>
        <FramePanel className="flex items-center justify-between gap-3">
          <div className="flex min-w-0 items-center gap-2">
            <CloudSunIcon className="size-4 shrink-0 text-muted-foreground" />
            <div className="flex min-w-0 flex-col gap-0.5">
              <span className="text-sm font-medium">Previsão do tempo</span>
              <span className="text-xs text-muted-foreground">
                {podeTrocar ? 'Escolha a cidade ou informe a cidade de cada obra' : 'Informe a cidade de cada obra'}
              </span>
            </div>
          </div>
          {podeTrocar && <EscolherCidade rotulo="Escolher cidade" variante="outline" />}
        </FramePanel>
      </Frame>
    )
  }

  const { previsao } = atual
  const diasChuva = previsao?.dias.filter((d) => d.risco === 'chuva') ?? []
  const itensLocalidade = localidades.map((l) => ({
    value: l.chave,
    label: l.totalObras > 0 ? `${l.rotulo} · ${obrasNoTexto(l.totalObras)}` : l.rotulo,
  }))

  return (
    <Frame spacing="default" className={cn('min-w-0', className)}>
      <FramePanel className="flex flex-col gap-2">
        <div className="flex items-center justify-between gap-2">
          <div className="flex min-w-0 items-center gap-2">
            {previsao?.atual && (
              <span className="text-lg font-semibold tracking-tight tabular-nums">{previsao.atual.temperatura}°</span>
            )}
            {localidades.length > 1 ? (
              <Select items={itensLocalidade} value={atual.chave} onValueChange={(v) => v && setChave(v as string)}>
                <SelectTrigger size="sm" aria-label="Cidade da previsão" className="min-w-0 max-w-full">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  {itensLocalidade.map((l) => (
                    <SelectItem key={l.value} value={l.value}>
                      {l.label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            ) : (
              <span className="truncate text-xs text-muted-foreground">
                {previsao?.atual ? `${previsao.atual.descricao} em ` : ''}
                {atual.rotulo}
              </span>
            )}
          </div>
          {podeTrocar && (atual.daEmpresa || !temCidadeEmpresa) && (
            <EscolherCidade rotulo={temCidadeEmpresa ? 'Trocar' : 'Cidade da empresa'} />
          )}
        </div>

        {previsao ? (
          <ol className="grid grid-cols-7 gap-0.5" aria-label={`Previsão dos próximos 7 dias em ${atual.rotulo}`}>
            {previsao.dias.map((d) => (
              <DiaColuna key={d.data} dia={d} hoje={hoje} />
            ))}
          </ol>
        ) : (
          <div className="flex items-center gap-2 py-2 text-xs text-muted-foreground">
            <CloudOffIcon className="size-4" />
            Previsão indisponível agora. Tente de novo mais tarde.
          </div>
        )}

        {obras.length > 0 ? (
          <Alert variant="info">
            <CloudRainIcon />
            <AlertTitle>
              {obras.length === 1 ? 'Chuva prevista em 1 obra' : `Chuva prevista em ${obras.length} obras`}
            </AlertTitle>
            <AlertDescription className="text-xs">
              <ul className="flex flex-col gap-0.5">
                {obras.slice(0, 5).map((o) => (
                  <li key={o.id} className="min-w-0">
                    <Link href={`/projetos/${o.id}`} className="font-medium underline-offset-2 hover:underline">
                      {o.nome}
                    </Link>{' '}
                    <span className="text-muted-foreground">
                      {localidades.length > 1 && `${o.cidade} · `}
                      {o.motivo === 'inicio' ? 'início ' : ''}
                      {o.dias.length > 3
                        ? `${o.dias.length} dias de chuva`
                        : listaDias(o.dias.map((data) => ({ data }) as DiaPrevisao), hoje)}
                    </span>
                  </li>
                ))}
                {obras.length > 5 && <li className="text-muted-foreground">e mais {obras.length - 5}</li>}
              </ul>
            </AlertDescription>
          </Alert>
        ) : (
          diasChuva.length > 0 && (
            <Alert variant="info">
              <CloudRainIcon />
              <AlertTitle>{tituloChuva(diasChuva, previsao?.dias.length ?? 7, hoje)}</AlertTitle>
              <AlertDescription className="text-xs">
                Vale reprogramar serviços externos, como piso, fachada e concretagem.
              </AlertDescription>
            </Alert>
          )
        )}
      </FramePanel>
    </Frame>
  )
}
