'use client'

import { useState } from 'react'
import { useRouter } from 'next/navigation'
import { CheckIcon } from 'lucide-react'
import { createClient } from '@/lib/supabase/client'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Spinner } from '@/components/ui/spinner'

// Nome de quem está logado (aparece no menu do usuário).
export function NomeUsuario({
  userId,
  nomeAtual,
  cargoAtual = '',
  email,
}: {
  userId: string
  nomeAtual: string
  cargoAtual?: string
  email: string
}) {
  const router = useRouter()
  const [nome, setNome] = useState(nomeAtual)
  const [cargo, setCargo] = useState(cargoAtual)
  const mudou = nome.trim() !== nomeAtual.trim() || cargo.trim() !== cargoAtual.trim()
  const [salvando, setSalvando] = useState(false)
  const [salvo, setSalvo] = useState(false)
  const [erro, setErro] = useState<string | null>(null)

  async function salvar(e: React.FormEvent) {
    e.preventDefault()
    setSalvando(true)
    setErro(null)
    const { error } = await createClient()
      .from('perfis')
      .upsert({
        user_id: userId,
        nome: nome.trim() || null,
        cargo: cargo.trim() || null,
        updated_at: new Date().toISOString(),
      })
    setSalvando(false)
    if (error) {
      setErro(`Não foi possível salvar: ${error.message}`)
      return
    }
    setSalvo(true)
    router.refresh()
  }

  return (
    <form onSubmit={salvar} className="flex flex-col gap-4">
      <Field data-invalid={!!erro || undefined}>
        <FieldLabel htmlFor="conta-nome">Seu nome</FieldLabel>
        <Input
          id="conta-nome"
          value={nome}
          autoComplete="name"
          placeholder="Seu nome"
          onChange={(e) => {
            setNome(e.target.value)
            setSalvo(false)
          }}
        />
        {erro && <FieldError>{erro}</FieldError>}
      </Field>
      <Field>
        <FieldLabel htmlFor="conta-cargo">Cargo ou profissão</FieldLabel>
        <Input
          id="conta-cargo"
          value={cargo}
          autoComplete="organization-title"
          placeholder="Ex.: Engenheiro civil, Mestre de obras"
          onChange={(e) => {
            setCargo(e.target.value)
            setSalvo(false)
          }}
        />
      </Field>
      <Field>
        <FieldLabel htmlFor="conta-email">E-mail de acesso</FieldLabel>
        <Input id="conta-email" value={email} readOnly disabled />
      </Field>
      <div className="flex justify-end">
        <Button type="submit" disabled={salvando || !mudou}>
          {salvando ? <Spinner data-icon="inline-start" /> : salvo ? <CheckIcon data-icon="inline-start" /> : null}
          {salvo && !mudou ? 'Salvo' : 'Salvar'}
        </Button>
      </div>
    </form>
  )
}
