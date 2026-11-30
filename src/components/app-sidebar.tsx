'use client'

import Link from 'next/link'
import { usePathname, useRouter, useSearchParams } from 'next/navigation'
import { Fragment, useEffect, useMemo, useRef, useState, type MouseEvent } from 'react'
import {
  ArrowLeftIcon,
  BriefcaseBusinessIcon,
  CalendarDaysIcon,
  HouseIcon,
  Building2Icon,
  FunnelIcon,
  ChevronRightIcon,
  ChevronsUpDownIcon,
  KeyRoundIcon,
  CircleUserRoundIcon,
  FolderKanbanIcon,
  LogOutIcon,
  NotebookPenIcon,
  PlusIcon,
  UsersIcon,
  HardHatIcon,
  SettingsIcon,
  ShieldCheckIcon,
  SparklesIcon,
  WalletIcon,
} from 'lucide-react'
import { textoDiasRestantes } from '@/lib/assinatura'
import { limparPaginasOffline } from '@/components/pwa/registrar-sw'
import { Progress } from '@/components/ui/progress'
import { cn } from '@/lib/utils'
import { createClient } from '@/lib/supabase/client'
import { iniciais } from '@/lib/formato'
import { STATUS_PROJETO_LABEL, type Projeto, type StatusProjeto } from '@/types'
import { AssistenteVoz } from '@/components/assistente/assistente-voz'
import { BuscaGlobal } from '@/components/busca/busca-global'
import { IconTile } from '@/components/reui/icon-tile'
import { MenuTema } from '@/components/tema/menu-tema'
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from '@/components/ui/collapsible'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Button } from '@/components/ui/button'
import {
  Breadcrumb,
  BreadcrumbItem,
  BreadcrumbLink,
  BreadcrumbList,
  BreadcrumbPage,
  BreadcrumbSeparator,
} from '@/components/ui/breadcrumb'
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuGroup,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { Separator } from '@/components/ui/separator'
import {
  Sidebar,
  SidebarContent,
  SidebarFooter,
  SidebarGroup,
  SidebarGroupAction,
  SidebarGroupContent,
  SidebarGroupLabel,
  SidebarHeader,
  SidebarMenu,
  SidebarMenuAction,
  SidebarMenuButton,
  SidebarMenuItem,
  SidebarMenuSub,
  SidebarMenuSubButton,
  SidebarMenuSubItem,
  SidebarRail,
  SidebarSeparator,
  SidebarTrigger,
  useSidebar,
} from '@/components/ui/sidebar'

// Cor do ponto de status (identidade do status, via tokens semânticos).
const PONTO_STATUS: Record<StatusProjeto, string> = {
  planejamento: 'bg-info',
  em_execucao: 'bg-primary',
  pausado: 'bg-warning',
  completo: 'bg-success',
}

// Menu agrupado pela jornada do cliente: o dia a dia no topo, depois
// vender (negócios e clientes), executar (obras e diário) e gerir a empresa.
// Itens cujo conteúdo se divide (negócios por situação, abas do financeiro)
// abrem essas partes como subitens. Modo de ver (quadro/lista, dia/semana)
// fica na própria tela, não no menu.
type SubItem = { rotulo: string; href: string; param: string; valor: string; padrao?: boolean }
type ItemNav = { href: string; rotulo: string; icone: typeof HouseIcon; subitens?: SubItem[] }

const SECOES_MENU: { id: string; rotulo?: string; itens: ItemNav[] }[] = [
  {
    id: 'dia',
    itens: [
      { href: '/inicio', rotulo: 'Início', icone: HouseIcon },
      { href: '/agenda', rotulo: 'Agenda', icone: CalendarDaysIcon },
    ],
  },
  {
    id: 'vendas',
    rotulo: 'Vendas',
    itens: [
      {
        href: '/funil',
        rotulo: 'Negócios',
        icone: FunnelIcon,
        subitens: [
          { rotulo: 'Em aberto', href: '/funil', param: 'situacao', valor: 'abertos', padrao: true },
          { rotulo: 'Ganhos', href: '/funil?situacao=ganhos', param: 'situacao', valor: 'ganhos' },
          { rotulo: 'Perdidos', href: '/funil?situacao=perdidos', param: 'situacao', valor: 'perdidos' },
        ],
      },
      { href: '/clientes', rotulo: 'Clientes', icone: BriefcaseBusinessIcon },
    ],
  },
  {
    id: 'obras',
    rotulo: 'Obras',
    itens: [
      { href: '/projetos', rotulo: 'Todas as obras', icone: FolderKanbanIcon },
      { href: '/diario', rotulo: 'Diário de obra', icone: NotebookPenIcon },
    ],
  },
  {
    id: 'gestao',
    rotulo: 'Gestão',
    itens: [
      {
        href: '/financeiro',
        rotulo: 'Financeiro',
        icone: WalletIcon,
        subitens: [
          { rotulo: 'A receber', href: '/financeiro?aba=receber', param: 'aba', valor: 'receber' },
          { rotulo: 'Atrasados', href: '/financeiro?aba=atrasados', param: 'aba', valor: 'atrasados' },
          { rotulo: 'Recebido no mês', href: '/financeiro?aba=mes', param: 'aba', valor: 'mes' },
          { rotulo: 'Margem por obra', href: '/financeiro?aba=margem', param: 'aba', valor: 'margem' },
        ],
      },
      { href: '/equipe', rotulo: 'Equipe', icone: UsersIcon },
    ],
  },
]

function rotaAtiva(href: string, pathname: string) {
  if (href === '/projetos') return pathname === '/projetos' || pathname === '/projetos/novo'
  return pathname.startsWith(href)
}

// Item do menu. Com subitens, abre sozinho quando a tela dele está aberta
// (ao clicar, a tela abre e as abas aparecem logo abaixo); a seta abre e
// fecha à mão.
function ItemMenu({ item }: { item: ItemNav }) {
  const pathname = usePathname()
  const busca = useSearchParams()
  const ativo = rotaAtiva(item.href, pathname)
  const [manual, setManual] = useState<boolean | null>(null)
  const aberto = manual ?? ativo
  const Icone = item.icone

  const botao = (
    <SidebarMenuButton
      isActive={ativo}
      tooltip={item.rotulo}
      render={<Link href={item.href} aria-current={ativo ? 'page' : undefined} />}
      onClick={() => setManual(null)}
    >
      <Icone />
      <span>{item.rotulo}</span>
    </SidebarMenuButton>
  )

  if (!item.subitens) return <SidebarMenuItem>{botao}</SidebarMenuItem>

  // Na tela do item (não em camadas abaixo dela), marca a aba aberta.
  const naTela = pathname === item.href
  return (
    <Collapsible open={aberto} onOpenChange={(v) => setManual(v)} render={<SidebarMenuItem />}>
      {botao}
      <CollapsibleTrigger
        render={<SidebarMenuAction />}
        aria-label={aberto ? `Fechar opções de ${item.rotulo}` : `Abrir opções de ${item.rotulo}`}
      >
        <ChevronRightIcon className={cn('transition-transform duration-200', aberto && 'rotate-90')} />
      </CollapsibleTrigger>
      <CollapsibleContent>
        <SidebarMenuSub>
          {item.subitens.map((sub) => {
            const valor = busca.get(sub.param)
            const subAtivo = naTela && (valor === sub.valor || (!valor && !!sub.padrao))
            return (
              <SidebarMenuSubItem key={sub.href}>
                <SidebarMenuSubButton
                  isActive={subAtivo}
                  render={<Link href={sub.href} aria-current={subAtivo ? 'page' : undefined} />}
                >
                  <span>{sub.rotulo}</span>
                </SidebarMenuSubButton>
              </SidebarMenuSubItem>
            )
          })}
        </SidebarMenuSub>
      </CollapsibleContent>
    </Collapsible>
  )
}

// Atalhos no menu: só as obras ativas (planejamento e em execução), as mais
// recentes primeiro. A lista completa, com filtro, fica na tela de Obras.
const STATUS_ATIVOS: StatusProjeto[] = ['em_execucao', 'planejamento']
const MAX_ATALHOS = 5

/** O que quem está logado pode abrir (vem das permissões; o dono vê tudo). */
export type MenuPermitido = {
  modulos: string[]
  /** Módulos em que a pessoa pode criar e editar. */
  editar?: string[]
  empresa: boolean
  assinatura: boolean
  acessos: boolean
}

// Rota do menu → módulo de permissão. Rotas fora da lista aparecem para todos.
const MODULO_DA_ROTA: Record<string, string> = {
  '/agenda': 'agenda',
  '/projetos': 'obras',
  '/diario': 'diario',
  '/funil': 'negocios',
  '/clientes': 'clientes',
  '/financeiro': 'financeiro',
  '/equipe': 'equipe',
}

type Props = {
  empresaNome: string
  email: string
  projetos: Projeto[]
  /** Teste grátis em andamento (null quando já assinou ou é cortesia). */
  teste: { dias: number; progresso: number } | null
  /** Dono da plataforma: vê o painel do admin master. */
  adminMaster?: boolean
  /** URL assinada do logo da empresa (no topo do menu). */
  logoUrl?: string | null
  /** Quem está logado: nome e foto de Minha conta. */
  usuario?: { nome: string | null; cargo?: string | null; fotoUrl: string | null }
  /** Sem isto, mostra tudo (dono). */
  permitido?: MenuPermitido
}

export function AppSidebar({
  empresaNome,
  email,
  projetos,
  teste,
  adminMaster = false,
  logoUrl = null,
  usuario,
  permitido,
}: Props) {
  const rotaVisivel = (href: string) => {
    const modulo = MODULO_DA_ROTA[href]
    return !permitido || !modulo || permitido.modulos.includes(modulo)
  }
  // Sem nome em Minha conta: o dono aparece como a empresa; quem foi
  // convidado, pelo começo do e-mail.
  const nomeExibido = usuario?.nome || (permitido ? email.split('@')[0] : empresaNome)
  const pathname = usePathname()
  const router = useRouter()
  const { isMobile, setOpenMobile } = useSidebar()

  // No celular o menu é uma gaveta: ao tocar num link, ela fecha sozinha.
  function fecharSeLink(evento: MouseEvent<HTMLDivElement>) {
    if (isMobile && (evento.target as HTMLElement).closest('a')) setOpenMobile(false)
  }

  const obrasAtivas = useMemo(
    () => projetos.filter((p) => STATUS_ATIVOS.includes(p.status)),
    [projetos]
  )
  const atalhos = obrasAtivas.slice(0, MAX_ATALHOS)

  async function sair() {
    limparPaginasOffline()
    await createClient().auth.signOut()
    router.push('/login')
    router.refresh()
  }

  return (
    <Sidebar>
      <div className="contents" onClick={fecharSeLink}>
      <SidebarHeader>
        <SidebarMenu>
          <SidebarMenuItem>
            <SidebarMenuButton size="lg" render={<Link href="/inicio" />}>
              {logoUrl ? (
                <span className="flex size-8 shrink-0 items-center justify-center overflow-hidden rounded-md">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img src={logoUrl} alt="" className="size-full object-contain" />
                </span>
              ) : (
                <IconTile variant="solid" size="sm" aria-hidden>
                  <HardHatIcon />
                </IconTile>
              )}
              <span className="flex min-w-0 flex-col gap-0.5 leading-none">
                <span className="truncate font-semibold tracking-tight">{empresaNome}</span>
                <span className="truncate text-xs text-muted-foreground">Galaxie Obras</span>
              </span>
            </SidebarMenuButton>
          </SidebarMenuItem>
        </SidebarMenu>
      </SidebarHeader>

      <SidebarContent>
        {SECOES_MENU.map((secao) => {
          const itens = secao.itens.filter((item) => rotaVisivel(item.href))
          if (itens.length === 0) return null
          return (
            <SidebarGroup key={secao.id}>
              {secao.rotulo && <SidebarGroupLabel>{secao.rotulo}</SidebarGroupLabel>}
              <SidebarGroupContent>
                <SidebarMenu>
                  {itens.map((item) => (
                    <ItemMenu key={item.href} item={item} />
                  ))}
                </SidebarMenu>
              </SidebarGroupContent>
            </SidebarGroup>
          )
        })}

        {rotaVisivel('/projetos') && (
        <>
        <SidebarSeparator />

        <SidebarGroup>
          <SidebarGroupLabel>Obras em andamento</SidebarGroupLabel>
          {(!permitido || permitido.editar?.includes('obras')) && (
            <SidebarGroupAction
              render={<Link href="/projetos/novo" />}
              aria-label="Nova obra"
              title="Nova obra"
            >
              <PlusIcon />
            </SidebarGroupAction>
          )}
          <SidebarGroupContent>
            {atalhos.length === 0 ? (
              <p className="px-2 py-2 text-xs text-muted-foreground">
                {projetos.length === 0 ? 'Nenhuma obra cadastrada ainda.' : 'Nenhuma obra em andamento.'}
              </p>
            ) : (
              <SidebarMenu>
                {atalhos.map((p) => {
                  const ativo = pathname.startsWith(`/projetos/${p.id}`)
                  return (
                    <SidebarMenuItem key={p.id}>
                      <SidebarMenuButton
                        isActive={ativo}
                        render={
                          <Link href={`/projetos/${p.id}`} aria-current={ativo ? 'page' : undefined} />
                        }
                      >
                        <span
                          aria-hidden
                          className={cn('mx-1 size-1.5 shrink-0 rounded-full', PONTO_STATUS[p.status])}
                        />
                        <span className="min-w-0 flex-1 truncate">{p.nome}</span>
                        <span className="sr-only">{STATUS_PROJETO_LABEL[p.status]}</span>
                        <span className="shrink-0 text-xs text-muted-foreground tabular-nums">
                          {p.percentual_conclusao}%
                        </span>
                      </SidebarMenuButton>
                    </SidebarMenuItem>
                  )
                })}
              </SidebarMenu>
            )}
            {projetos.length > atalhos.length && (
              <SidebarMenu>
                <SidebarMenuItem>
                  <SidebarMenuButton
                    size="sm"
                    className="text-muted-foreground"
                    render={<Link href="/projetos" />}
                  >
                    <ChevronRightIcon />
                    <span>Ver todas as obras ({projetos.length})</span>
                  </SidebarMenuButton>
                </SidebarMenuItem>
              </SidebarMenu>
            )}
          </SidebarGroupContent>
        </SidebarGroup>
        </>
        )}
      </SidebarContent>

      <SidebarFooter>
        {teste && (!permitido || permitido.assinatura) && (
          <Link
            href="/assinatura"
            className="flex flex-col gap-2 rounded-md border bg-card p-3 text-card-foreground transition-colors hover:bg-accent group-data-[collapsible=icon]:hidden"
          >
            <span className="flex items-center gap-2 text-sm font-medium">
              <SparklesIcon className="size-4 text-primary" aria-hidden />
              Teste grátis
              <span className="ml-auto text-xs font-normal text-muted-foreground tabular-nums">
                {textoDiasRestantes(teste.dias)}
              </span>
            </span>
            <Progress value={teste.progresso} aria-label="Quanto do teste grátis já passou" />
            <span className="text-xs text-muted-foreground">Ver planos e assinatura</span>
          </Link>
        )}
        <SidebarMenu>
          <SidebarMenuItem>
            <DropdownMenu>
              <DropdownMenuTrigger
                render={
                  <SidebarMenuButton
                    size="lg"
                    isActive={pathname.startsWith('/empresa') ||
                      pathname.startsWith('/conta') ||
                      pathname.startsWith('/acessos') ||
                      pathname.startsWith('/ajustes') ||
                      pathname.startsWith('/assinatura')}
                  />
                }
              >
                <Avatar className="size-8">
                  {usuario?.fotoUrl && <AvatarImage src={usuario.fotoUrl} alt="" />}
                  <AvatarFallback>{iniciais(nomeExibido) || '?'}</AvatarFallback>
                </Avatar>
                <span className="flex min-w-0 flex-1 flex-col gap-0.5 leading-none">
                  <span className="truncate font-medium">{nomeExibido}</span>
                  <span className="truncate text-xs text-muted-foreground">{usuario?.cargo || email}</span>
                </span>
                <ChevronsUpDownIcon className="ml-auto" />
              </DropdownMenuTrigger>
              <DropdownMenuContent side="top" align="start" className="min-w-56">
                <DropdownMenuGroup>
                  <DropdownMenuLabel className="truncate">{email}</DropdownMenuLabel>
                </DropdownMenuGroup>
                <DropdownMenuSeparator />
                <DropdownMenuItem
                  render={<Link href="/conta" />}
                  onClick={() => isMobile && setOpenMobile(false)}
                >
                  <CircleUserRoundIcon />
                  Minha conta
                </DropdownMenuItem>
                {(!permitido || permitido.empresa) && (
                  <DropdownMenuItem
                    render={<Link href="/empresa" />}
                    onClick={() => isMobile && setOpenMobile(false)}
                  >
                    <Building2Icon />
                    Empresa
                  </DropdownMenuItem>
                )}
                {(!permitido || permitido.acessos) && (
                  <DropdownMenuItem
                    render={<Link href="/acessos" />}
                    onClick={() => isMobile && setOpenMobile(false)}
                  >
                    <KeyRoundIcon />
                    Acessos da equipe
                  </DropdownMenuItem>
                )}
                {(!permitido || permitido.empresa) && (
                  <DropdownMenuItem
                    render={<Link href="/ajustes" />}
                    onClick={() => isMobile && setOpenMobile(false)}
                  >
                    <SettingsIcon />
                    Ajustes
                  </DropdownMenuItem>
                )}
                {(!permitido || permitido.assinatura) && (
                  <DropdownMenuItem
                    render={<Link href="/assinatura" />}
                    onClick={() => isMobile && setOpenMobile(false)}
                  >
                    <SparklesIcon />
                    Assinatura
                  </DropdownMenuItem>
                )}
                {adminMaster && (
                  <DropdownMenuItem
                    render={<Link href="/admin" />}
                    onClick={() => isMobile && setOpenMobile(false)}
                  >
                    <ShieldCheckIcon />
                    Admin master
                  </DropdownMenuItem>
                )}
                <MenuTema />
                <DropdownMenuSeparator />
                <DropdownMenuItem onClick={sair}>
                  <LogOutIcon />
                  Sair
                </DropdownMenuItem>
              </DropdownMenuContent>
            </DropdownMenu>
          </SidebarMenuItem>
        </SidebarMenu>
      </SidebarFooter>
      </div>
      <SidebarRail />
    </Sidebar>
  )
}

const SECOES: Record<string, string> = {
  inicio: 'Início',
  agenda: 'Agenda',
  projetos: 'Obras',
  diario: 'Diário de obra',
  funil: 'Negócios',
  clientes: 'Clientes',
  financeiro: 'Financeiro',
  equipe: 'Equipe',
  empresa: 'Empresa',
  conta: 'Minha conta',
  acessos: 'Acessos',
  ajustes: 'Ajustes',
  assinatura: 'Assinatura',
  admin: 'Admin master',
}

type Camada = { id: string; nome: string }

// Cabeçalho fino do conteúdo. Navegação em camadas: em telas de detalhe
// aparece a seta de voltar, que desce uma camada (como no app do Claude no
// celular). No celular a camada atual vira o título; no computador fica a trilha.
export function AppHeader({
  projetos,
  clientes,
  assistenteConfigurado,
  podeConfigurarAssistente = true,
  empresaId,
}: {
  projetos: Camada[]
  clientes: Camada[]
  assistenteConfigurado: boolean
  podeConfigurarAssistente?: boolean
  empresaId: string
}) {
  const pathname = usePathname()
  const router = useRouter()
  const [secao, sub] = pathname.split('/').filter(Boolean)

  // Quantas telas foram vistas nesta sessão do app: com mais de uma, voltar
  // usa o histórico (mantém filtro e rolagem da tela anterior).
  const telasVistas = useRef(0)
  useEffect(() => {
    telasVistas.current += 1
  }, [pathname])

  const trilha: { rotulo: string; href?: string }[] = []
  if (secao && SECOES[secao]) {
    trilha.push({ rotulo: SECOES[secao], href: sub ? `/${secao}` : undefined })
    if (sub === 'novo') {
      trilha.push({
        rotulo: secao === 'projetos' ? 'Nova obra' : secao === 'equipe' ? 'Nova pessoa' : 'Novo cadastro',
      })
    } else if (sub === 'importar') {
      trilha.push({ rotulo: 'Importar planilha' })
    } else if (sub) {
      const lista = secao === 'projetos' ? projetos : secao === 'clientes' ? clientes : []
      trilha.push({ rotulo: lista.find((p) => p.id === sub)?.nome ?? (secao === 'funil' ? 'Negócio' : secao === 'equipe' ? 'Pessoa' : 'Detalhes') })
    }
  }
  const emCamada = Boolean(sub) && Boolean(SECOES[secao ?? ''])
  const atual = trilha.at(-1)?.rotulo

  function voltar() {
    if (telasVistas.current > 1) router.back()
    else router.push(`/${secao}`)
  }

  return (
    <header className="sticky top-0 z-10 flex h-12 shrink-0 items-center gap-2 border-b bg-background px-4">
      {emCamada ? (
        <Button variant="ghost" size="icon-sm" className="-ml-1.5" onClick={voltar} aria-label="Voltar">
          <ArrowLeftIcon />
        </Button>
      ) : null}
      <SidebarTrigger className={cn('-ml-1', emCamada && 'max-md:hidden')} />
      <Separator orientation="vertical" className={cn('my-auto h-4', emCamada && 'max-md:hidden')} />
      {emCamada && atual && (
        <span className="min-w-0 truncate text-sm font-medium md:hidden">{atual}</span>
      )}
      <Breadcrumb className={cn('min-w-0', emCamada && 'max-md:hidden')}>
        <BreadcrumbList className="flex-nowrap">
          {trilha.map((item, i) => (
            <Fragment key={`${item.rotulo}-${i}`}>
              {i > 0 && <BreadcrumbSeparator />}
              <BreadcrumbItem className="min-w-0">
                {item.href ? (
                  <BreadcrumbLink render={<Link href={item.href} />}>{item.rotulo}</BreadcrumbLink>
                ) : (
                  <BreadcrumbPage className="truncate">{item.rotulo}</BreadcrumbPage>
                )}
              </BreadcrumbItem>
            </Fragment>
          ))}
        </BreadcrumbList>
      </Breadcrumb>
      <div className="ml-auto flex shrink-0 items-center gap-2">
        <BuscaGlobal empresaId={empresaId} />
        <AssistenteVoz
          configurado={assistenteConfigurado}
          podeConfigurar={podeConfigurarAssistente}
          empresaId={empresaId}
        />
      </div>
    </header>
  )
}
