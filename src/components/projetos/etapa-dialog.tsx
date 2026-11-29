'use client'

import { useEffect, useRef, useState } from 'react'
import { toast } from 'sonner'
import { CameraIcon, ImagePlusIcon, XIcon } from 'lucide-react'
import { createClient } from '@/lib/supabase/client'
import { compactarParaWebp } from '@/lib/diario/foto-webp'
import { STATUS_ETAPA_LABEL, type Etapa, type MembroEquipe, type StatusEtapa } from '@/types'
import { BotaoVoz } from '@/components/voz/botao-voz'
import { Button } from '@/components/ui/button'
import {
  Dialog,
  DialogContent,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog'
import { Field, FieldError, FieldGroup, FieldLabel } from '@/components/ui/field'
import { InputGroup, InputGroupAddon, InputGroupInput, InputGroupTextarea } from '@/components/ui/input-group'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Spinner } from '@/components/ui/spinner'
import { Slider } from '@/components/ui/slider'
import { Separator } from '@/components/ui/separator'
import { CampoData } from '@/components/projetos/campo-data'

const SEM_RESPONSAVEL = 'nenhum'
const BUCKET = 'arquivos'
const MAX_FOTOS = 20

/** Foto da etapa na tela: já salva (caminho) ou nova, compactada e à espera do Salvar. */
type FotoEtapa = { id: string; url: string; caminho?: string; nova?: Blob }

function formatarKB(bytes: number): string {
  return bytes < 1024 * 1024
    ? `${Math.max(1, Math.round(bytes / 1024))} KB`
    : `${(bytes / 1024 / 1024).toLocaleString('pt-BR', { maximumFractionDigits: 1 })} MB`
}

const ITENS_STATUS = (Object.entries(STATUS_ETAPA_LABEL) as [StatusEtapa, string][]).map(
  ([value, label]) => ({ value, label })
)

type Props = {
  empresaId: string
  aberto: boolean
  onOpenChange: (aberto: boolean) => void
  projetoId: string
  equipe: MembroEquipe[]
  /** Etapa a editar; ausente = nova etapa. */
  etapa?: Etapa | null
  statusInicial?: StatusEtapa
  ordem: number
  onSalva: (etapa: Etapa) => void
}

export function EtapaDialog(props: Props) {
  return (
    <Dialog open={props.aberto} onOpenChange={props.onOpenChange}>
      <DialogContent className="max-h-[92dvh] overflow-y-auto sm:max-w-xl">
        {/* Remonta a cada abertura para começar dos valores certos. */}
        {props.aberto && <FormEtapa {...props} />}
      </DialogContent>
    </Dialog>
  )
}

function FormEtapa({ empresaId, onOpenChange, projetoId, equipe, etapa, statusInicial, ordem, onSalva }: Props) {
  const [nome, setNome] = useState(etapa?.nome ?? '')
  const [responsavelId, setResponsavelId] = useState(etapa?.responsavel_id ?? SEM_RESPONSAVEL)
  const [status, setStatus] = useState<StatusEtapa>(etapa?.status ?? statusInicial ?? 'pendente')
  const [dataPrazo, setDataPrazo] = useState(etapa?.data_prazo?.slice(0, 10) ?? '')
  const [dataInicio, setDataInicio] = useState(etapa?.data_inicio?.slice(0, 10) ?? '')
  const [detalhes, setDetalhes] = useState(etapa?.detalhes ?? '')
  const [progresso, setProgresso] = useState<number>(
    etapa?.progresso ?? (etapa?.status === 'concluida' ? 100 : 0)
  )
  const [fotos, setFotos] = useState<FotoEtapa[]>([])
  const [removidas, setRemovidas] = useState<FotoEtapa[]>([])
  const [processando, setProcessando] = useState(0)
  const [enviando, setEnviando] = useState<{ feitos: number; total: number } | null>(null)
  const camera = useRef<HTMLInputElement>(null)
  const galeria = useRef<HTMLInputElement>(null)
  const novas = fotos.filter((f) => f.nova)
  const tamanhoNovas = novas.reduce((s, f) => s + (f.nova?.size ?? 0), 0)

  // Fotos já salvas da etapa, com URL assinada (bucket privado).
  useEffect(() => {
    if (!etapa) return
    let ativo = true
    void (async () => {
      const supabase = createClient()
      const { data } = await supabase
        .from('arquivos')
        .select('id, caminho')
        .eq('etapa_id', etapa.id)
        .order('created_at')
      if (!ativo || !data?.length) return
      const { data: urls } = await supabase.storage
        .from(BUCKET)
        .createSignedUrls(data.map((a) => a.caminho), 3600)
      const mapa = new Map(urls?.map((u) => [u.path, u.signedUrl]) ?? [])
      if (!ativo) return
      setFotos((atual) => [
        ...data.map((a) => ({ id: a.id, caminho: a.caminho, url: mapa.get(a.caminho) ?? '' })),
        ...atual.filter((f) => f.nova),
      ])
    })()
    return () => {
      ativo = false
    }
  }, [etapa])

  // Libera as prévias locais (blob:) ao fechar.
  const fotosRef = useRef(fotos)
  useEffect(() => {
    fotosRef.current = fotos
  }, [fotos])
  useEffect(
    () => () => fotosRef.current.forEach((f) => f.nova && URL.revokeObjectURL(f.url)),
    []
  )

  async function adicionarFotos(lista: FileList | null) {
    const arquivos = Array.from(lista ?? []).filter((f) => f.type.startsWith('image/') || f.type === '')
    if (!arquivos.length) return
    const vagas = MAX_FOTOS - fotos.length
    if (arquivos.length > vagas) toast.warning(`Até ${MAX_FOTOS} fotos por etapa.`)
    const lote = arquivos.slice(0, Math.max(0, vagas))
    setProcessando((n) => n + lote.length)
    for (const arquivo of lote) {
      try {
        // Sempre compacta e converte para WebP antes de subir.
        const { blob } = await compactarParaWebp(arquivo)
        const url = URL.createObjectURL(blob)
        setFotos((atual) => [...atual, { id: crypto.randomUUID(), url, nova: blob }])
      } catch {
        toast.error(`Não foi possível ler a foto ${arquivo.name}.`)
      } finally {
        setProcessando((n) => n - 1)
      }
    }
  }

  function removerFoto(f: FotoEtapa) {
    setFotos((atual) => atual.filter((x) => x.id !== f.id))
    if (f.nova) URL.revokeObjectURL(f.url)
    else setRemovidas((atual) => [...atual, f])
  }

  /** Envia as fotos novas e apaga as removidas. Devolve quantas falharam. */
  async function sincronizarFotos(etapaId: string): Promise<number> {
    const supabase = createClient()
    let falhas = 0
    if (removidas.length) {
      const ids = removidas.map((f) => f.id)
      const { error } = await supabase.from('arquivos').delete().in('id', ids)
      if (error) falhas += removidas.length
      else await supabase.storage.from(BUCKET).remove(removidas.map((f) => f.caminho!).filter(Boolean))
    }
    setEnviando({ feitos: 0, total: novas.length })
    // Numera a partir das fotos que já estavam salvas.
    const jaSalvas = fotos.length - novas.length
    for (const [i, f] of novas.entries()) {
      const id = f.id
      const caminho = `${empresaId}/projetos/${projetoId}/etapas/${etapaId}/${id}.webp`
      const { error: erroUpload } = await supabase.storage
        .from(BUCKET)
        .upload(caminho, f.nova!, { contentType: 'image/webp', upsert: true })
      if (erroUpload) {
        falhas++
      } else {
        const { error } = await supabase.from('arquivos').insert({
          id,
          empresa_id: empresaId,
          projeto_id: projetoId,
          etapa_id: etapaId,
          nome: `etapa-${nomeArquivo(nome)}-${jaSalvas + i + 1}.webp`,
          caminho,
          tamanho: f.nova!.size,
          tipo_mime: 'image/webp',
        })
        if (error) {
          falhas++
          await supabase.storage.from(BUCKET).remove([caminho])
        }
      }
      setEnviando({ feitos: i + 1, total: novas.length })
    }
    setEnviando(null)
    return falhas
  }
  const [erro, setErro] = useState<string | null>(null)
  const [salvando, setSalvando] = useState(false)

  const itensEquipe = [
    { value: SEM_RESPONSAVEL, label: 'Sem responsável' },
    ...equipe.map((m) => ({ value: m.id, label: m.funcao ? `${m.nome} · ${m.funcao}` : m.nome })),
  ]

  async function salvar(e: React.FormEvent) {
    e.preventDefault()
    if (!nome.trim()) {
      setErro('Dê um nome para a etapa.')
      return
    }
    setErro(null)
    setSalvando(true)
    const campos = {
      nome: nome.trim(),
      responsavel_id: responsavelId === SEM_RESPONSAVEL ? null : responsavelId,
      status,
      data_prazo: dataPrazo || null,
      data_inicio: dataInicio || null,
      detalhes: detalhes.trim() || null,
      progresso: status === 'concluida' ? 100 : progresso,
      atualizado_em: new Date().toISOString(),
    }
    const supabase = createClient()
    const { data, error } = etapa
      ? await supabase.from('etapas').update(campos).eq('id', etapa.id).select('*, equipe(nome)').single()
      : await supabase
          .from('etapas')
          .insert({ projeto_id: projetoId, ordem, ...campos })
          .select('*, equipe(nome)')
          .single()
    if (error || !data) {
      setSalvando(false)
      toast.error('Não foi possível salvar a etapa', { description: error?.message })
      return
    }
    const falhas = novas.length || removidas.length ? await sincronizarFotos(data.id) : 0
    setSalvando(false)
    if (falhas) {
      toast.error(falhas === 1 ? 'Uma foto não foi salva' : `${falhas} fotos não foram salvas`)
    } else {
      toast.success(etapa ? 'Etapa atualizada' : 'Etapa adicionada')
    }
    onSalva({ ...(data as Etapa), arquivos: [{ count: fotos.length - falhas }] })
    onOpenChange(false)
  }

  return (
    <form onSubmit={salvar} noValidate className="flex flex-col gap-6">
      <DialogHeader>
        <DialogTitle>{etapa ? 'Editar etapa' : 'Nova etapa'}</DialogTitle>
      </DialogHeader>

      <FieldGroup>
        <Field data-invalid={Boolean(erro) || undefined}>
          <FieldLabel htmlFor="etapa-nome">Etapa</FieldLabel>
          <InputGroup>
            <InputGroupInput
              id="etapa-nome"
              value={nome}
              onChange={(e) => setNome(e.target.value)}
              placeholder="Ex.: Regularização do contrapiso"
              aria-invalid={Boolean(erro) || undefined}
              autoFocus
            />
            <InputGroupAddon align="inline-end">
              <BotaoVoz size="icon-xs" rotulo="Ditar a etapa" onParcial={setNome} onFinal={setNome} />
            </InputGroupAddon>
          </InputGroup>
          {erro && <FieldError>{erro}</FieldError>}
        </Field>

        <div className="grid gap-4 sm:grid-cols-2">
          <Field>
            <FieldLabel htmlFor="etapa-status">Status</FieldLabel>
            <Select items={ITENS_STATUS} value={status} onValueChange={(v) => v && setStatus(v as StatusEtapa)}>
              <SelectTrigger id="etapa-status" className="w-full">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {ITENS_STATUS.map((s) => (
                  <SelectItem key={s.value} value={s.value}>
                    {s.label}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </Field>
          <Field>
            <FieldLabel htmlFor="etapa-prazo">Prazo</FieldLabel>
            <CampoData id="etapa-prazo" valor={dataPrazo} onChange={setDataPrazo} />
          </Field>
        </div>

        <Field>
          <FieldLabel htmlFor="etapa-responsavel">Responsável</FieldLabel>
          <Select
            items={itensEquipe}
            value={responsavelId}
            onValueChange={(v) => setResponsavelId((v as string | null) ?? SEM_RESPONSAVEL)}
          >
            <SelectTrigger id="etapa-responsavel" className="w-full">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {itensEquipe.map((m) => (
                <SelectItem key={m.value} value={m.value}>
                  {m.label}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        </Field>
      </FieldGroup>

      <Separator />

      <FieldGroup>
        <div className="grid gap-4 sm:grid-cols-2">
          <Field>
            <FieldLabel htmlFor="etapa-inicio">Início</FieldLabel>
            <CampoData id="etapa-inicio" valor={dataInicio} onChange={setDataInicio} />
          </Field>
          <Field>
            <div className="flex items-center justify-between gap-2">
              <FieldLabel htmlFor="etapa-progresso">Progresso</FieldLabel>
              <span className="text-sm tabular-nums text-muted-foreground">
                {status === 'concluida' ? 100 : progresso}%
              </span>
            </div>
            <Slider
              id="etapa-progresso"
              aria-label="Progresso da etapa"
              min={0}
              max={100}
              step={5}
              value={[status === 'concluida' ? 100 : progresso]}
              disabled={status === 'concluida'}
              onValueChange={(v) => setProgresso(Array.isArray(v) ? v[0] : (v as number))}
              className="py-2"
            />
          </Field>
        </div>

        <Field>
          <FieldLabel htmlFor="etapa-detalhes">Detalhes do acompanhamento</FieldLabel>
          <InputGroup>
            <InputGroupTextarea
              id="etapa-detalhes"
              value={detalhes}
              onChange={(e) => setDetalhes(e.target.value)}
              placeholder="O que foi feito, material usado, pendências, observações para o cliente…"
              rows={4}
              className="min-h-24"
            />
            <InputGroupAddon align="block-end" className="justify-end">
              <BotaoVoz
                size="icon-xs"
                rotulo="Ditar os detalhes"
                onFinal={(t) => setDetalhes((atual) => (atual.trim() ? `${atual.trim()} ${t}` : t))}
              />
            </InputGroupAddon>
          </InputGroup>
        </Field>

        <Field>
          <div className="flex items-center justify-between gap-2">
            <FieldLabel>Fotos</FieldLabel>
            {novas.length > 0 && (
              <span className="text-xs text-muted-foreground tabular-nums">
                {`${novas.length} nova${novas.length > 1 ? 's' : ''} · ${formatarKB(tamanhoNovas)} em WebP`}
              </span>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <Button type="button" variant="outline" size="sm" onClick={() => camera.current?.click()}>
              <CameraIcon data-icon="inline-start" />
              Tirar foto
            </Button>
            <Button type="button" variant="outline" size="sm" onClick={() => galeria.current?.click()}>
              <ImagePlusIcon data-icon="inline-start" />
              Da galeria
            </Button>
            {processando > 0 && (
              <span className="flex items-center gap-2 text-sm text-muted-foreground">
                <Spinner />
                Compactando {processando} foto{processando > 1 ? 's' : ''}…
              </span>
            )}
          </div>
          <input
            ref={camera}
            type="file"
            accept="image/*"
            capture="environment"
            className="sr-only"
            tabIndex={-1}
            aria-hidden="true"
            onChange={(e) => {
              void adicionarFotos(e.target.files)
              e.target.value = ''
            }}
          />
          <input
            ref={galeria}
            type="file"
            accept="image/*"
            multiple
            className="sr-only"
            tabIndex={-1}
            aria-hidden="true"
            data-testid="etapa-fotos-galeria"
            onChange={(e) => {
              void adicionarFotos(e.target.files)
              e.target.value = ''
            }}
          />
          {fotos.length > 0 && (
            <ul className="grid grid-cols-3 gap-2 sm:grid-cols-4">
              {fotos.map((f) => (
                <li key={f.id} className="relative aspect-square overflow-hidden rounded-md border bg-muted">
                  {f.url ? (
                    f.nova ? (
                      // Prévia local (blob:): next/image não se aplica.
                      // eslint-disable-next-line @next/next/no-img-element
                      <img src={f.url} alt="Foto da etapa" className="size-full object-cover" />
                    ) : (
                      <a href={f.url} target="_blank" rel="noopener noreferrer" aria-label="Abrir foto">
                        {/* URL assinada do bucket privado. */}
                        {/* eslint-disable-next-line @next/next/no-img-element */}
                        <img src={f.url} alt="Foto da etapa" className="size-full object-cover" />
                      </a>
                    )
                  ) : (
                    <Spinner className="m-auto size-full p-6 text-muted-foreground" />
                  )}
                  <Button
                    type="button"
                    size="icon-xs"
                    variant="secondary"
                    className="absolute top-1 right-1"
                    aria-label="Remover esta foto"
                    onClick={() => removerFoto(f)}
                  >
                    <XIcon />
                  </Button>
                </li>
              ))}
            </ul>
          )}
        </Field>
      </FieldGroup>

      <DialogFooter>
        <Button type="button" variant="outline" onClick={() => onOpenChange(false)} disabled={salvando}>
          Cancelar
        </Button>
        <Button type="submit" disabled={salvando || processando > 0}>
          {salvando && <Spinner data-icon="inline-start" />}
          {enviando && enviando.total > 0
            ? `Enviando fotos ${enviando.feitos}/${enviando.total}`
            : etapa
              ? 'Salvar'
              : 'Adicionar etapa'}
        </Button>
      </DialogFooter>
    </form>
  )
}

// Nome curto e seguro para o arquivo (sem acentos nem espaços).
function nomeArquivo(nome: string): string {
  return (
    nome
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-|-$/g, '')
      .slice(0, 40) || 'foto'
  )
}
