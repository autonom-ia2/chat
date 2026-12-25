# O Guia LENDO a Central de Ajuda, pela permissão de quem pergunta (issue #617).
#
# Antes disto o Guia só respondia pelo manual interno (`guia-produto.md`), que
# fala PARA quem opera a plataforma — cheio de nome de rota e de campo. A
# Central de Ajuda é o texto que a própria pessoa lê na tela, passo a passo, na
# língua da tela. Para "como faço X", ela é a fonte melhor: quem já escreveu o
# procedimento foi quem escreveu o artigo, e não vale reescrever aqui.
#
# Devolve o corpo do artigo para o modelo RESUMIR, não para ele repassar
# inteiro: a instrução do Guia pede poucas linhas, e o botão "ler o artigo
# completo" existe para quem quer o texto todo (#590, `mostrar_tela` guarda o
# mesmo tipo de estado; este guarda o artigo lido, do mesmo jeito).
class Autonomia::Agents::Tools::Native::GuiaCentral < Autonomia::Agents::Tools::Native::Base
  # Mesmo raciocínio do `GuiaLeitura::TETO`: abaixo do teto de saída da ferramenta. O artigo maior vem em partes (#4082).
  TETO = 20_000

  class << self
    # #2918: LÊ (lê a Central de Ajuda). Nas rodadas das prontas, a que escreve roda uma vez por turno.
    def escreve? = false

    def slug
      'ler_da_central'
    end

    def max_saida = ::Autonomia::Agents::Tools::Native::GuiaLeitura::MAX_SAIDA

    # #861 — o que pode ir para o registro de diagnóstico, com valor.
    def args_registraveis
      %w[ref termo]
    end

    def description
      'Lê a Central de Ajuda, o passo a passo que a própria pessoa lê. Com "termo", devolve a lista do que achou e o texto do ' \
        'primeiro; com "ref", o texto daquele artigo. O link "Ler o artigo" aparece quando o texto foi ' \
        'lido nesta pergunta e a referência está no campo `artigos` da resposta final; aberto por "ref", aparece sozinho. São até cinco por resposta.'
    end

    # Como começa o texto de um artigo na saída desta ferramenta: é por aqui que se sabe quais foram lidos no turno.
    def cabecalho(ref) = "Artigo #{ref} — "

    def params
      [
        { 'name' => 'termo', 'type' => 'string', 'required' => false,
          'description' => 'O que buscar, como a pessoa perguntaria (ex.: "como conecto o whatsapp").' },
        { 'name' => 'ref', 'type' => 'string', 'required' => false,
          'description' => 'A referência do artigo (ex.: "02-04").' },
        { 'name' => 'parte', 'type' => 'string', 'required' => false,
          'description' => 'Qual parte ler, quando o artigo diz que veio em partes.' }
      ]
    end
  end

  def call
    return recusa_sem_contexto if @operador.nil?

    ref = @params['ref'].to_s.strip
    return por_ref(ref) if ref.present?

    termo = @params['termo'].to_s.strip
    return por_termo(termo) if termo.present?

    'Preciso de um termo de busca ou de uma referência de artigo para consultar a Central de Ajuda.'
  end

  private

  def leitura
    @leitura ||= ::Autonomia::CentralDeAjuda::Leitura.new(account: @operador.account, account_user: @operador.account_user)
  end

  # Só a leitura por REF regista o artigo no contexto (o que vira o link "Ler o
  # artigo" na tela, #617, #636). É a única chamada em que o modelo escolheu o
  # artigo — pela ref de uma busca anterior ou dos fluxos que recebeu.
  def por_ref(ref)
    artigo = leitura.artigo(ref)
    return "Não encontrei nenhum artigo da Central de Ajuda com a referência \"#{ref}\"." if artigo.nil?

    guardar_artigo_lido(artigo)
    formatar(artigo)
  end

  # A busca por termo NÃO registra nada (medido na bateria real de 24/09/2026:
  # "criar etiqueta" trazia como primeiro resultado "Criar e editar uma Macro",
  # e esse virava o link errado). Ela só mostra a lista e o corpo do primeiro
  # PARA O MODELO LER — quem escolhe o artigo certo da lista é o modelo,
  # chamando de novo com `ref`.
  def por_termo(termo)
    resumos = leitura.buscar(termo)
    return "Não encontrei nada na Central de Ajuda para \"#{termo}\". Responda pelo que você já sabe." if resumos.empty?

    primeiro = leitura.artigo(resumos.first[:ref])
    [formatar_lista(resumos), primeiro && formatar(primeiro)].compact.join("\n\n")
  end

  def formatar_lista(resumos)
    linhas = resumos.map { |r| "- #{r[:ref]} #{r[:titulo]} — #{r[:descricao]}" }
    "Resultados na Central de Ajuda:\n#{linhas.join("\n")}"
  end

  # Não se chama `registrar`: esse nome é de saída de recusa para a varredura
  # (spec/support/varredura_de_recusas.rb, REGISTRADORES), e aqui não há recusa.
  def guardar_artigo_lido(artigo)
    resumo = leitura.resumo(artigo)
    @operador.artigo_lido(ref: resumo[:ref], titulo: resumo[:titulo])
  end

  # Só formata e divide pelo teto — não registra nada (ver `guardar_artigo_lido`).
  def formatar(artigo)
    resumo = leitura.resumo(artigo)
    cabendo("#{self.class.cabecalho(resumo[:ref])}#{resumo[:titulo]}\n\n#{artigo.content}")
  end

  def cabendo(texto)
    ::Autonomia::Guide::TextosLongos.new(parte: @params['parte'], reler: true).puro(texto, TETO)
  end

  # Sem saber a CONTA não há como filtrar o que a Central mostra (papel e
  # recursos ligados): acontece no Testar e no playground, sem ninguém logado.
  def recusa_sem_contexto
    'Não consigo consultar a Central de Ajuda agora porque não sei qual é a conta. Responda pelo que você já sabe.'
  end
end
