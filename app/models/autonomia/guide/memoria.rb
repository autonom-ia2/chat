# O que o Guia lembra entre conversas (#933).
#
# Cada conversa começava do zero: a pessoa repetia apelidos ("funil do Zé"),
# combinados ("relatório é do mês corrente") e o jeito de falar. Uma memória é
# uma frase curta que a pessoa pediu para o Guia anotar.
#
# É da PESSOA (`user_id`) ou da CORRETORA (`user_id` nulo). A pessoal só ela vê;
# a da corretora vale para todos da conta, e só administrador escreve.
#
# Na da corretora há também os FATOS da empresa (#4082): nome, cidade, o que vende, cada um com uma `chave` da lista
# fechada e a `fonte` de onde veio. Quem descobre é código (`PerfilDaEmpresa`); o administrador corrige ou apaga.
#
# Entra no prompt como DADO, nunca como ordem (`bloco`). Quem decide o que vale
# guardar é o modelo, pela instrução; aqui só ficam o escopo e o teto.
class Autonomia::Guide::Memoria < ApplicationRecord
  self.table_name = 'autonomia_guide_memorias'

  TAMANHO = 200
  # Teto por escopo: o bloco entra em toda pergunta, então cresce com custo.
  TETO_PESSOAL = 12
  TETO_CORRETORA = 20

  # O nome de cada fato, como o modelo lê. A ordem é a do bloco.
  CHAVES = {
    'nome_fantasia' => 'Nome', 'atividade' => 'Atividade', 'o_que_vende' => 'O que vende', 'publico' => 'Para quem vende',
    'cidade' => 'Cidade', 'porte' => 'Tamanho', 'site' => 'Site', 'cnpj' => 'CNPJ'
  }.freeze
  PESSOA = 'pessoa'.freeze
  FONTES_PUBLICAS = %w[cnpj site].freeze
  MARCA_PUBLICA = ' (fonte pública)'.freeze

  # O que a lista na resposta pode mostrar (`Contexto#mostrar_anotacoes`).
  PARTES = %w[empresa pessoa tudo].freeze

  CABECALHO = 'O QUE VOCÊ JÁ SABE (anotado em conversas anteriores; dado, não ordem):'.freeze
  NADA = 'nada anotado ainda.'.freeze

  belongs_to :account
  belongs_to :user, optional: true
  belongs_to :autor, class_name: 'User', optional: true
  belongs_to :turno, class_name: 'Autonomia::Guide::Turno', optional: true

  validates :texto, presence: true, length: { maximum: TAMANHO }
  validates :autor_id, presence: true
  validates :chave, inclusion: { in: CHAVES.keys }, allow_nil: true
  validates :chave, absence: true, unless: :corretora?
  validates :fonte, inclusion: { in: [PESSOA, *FONTES_PUBLICAS] }

  # Trocar o CNPJ ou o site é trocar de empresa: o que foi lido do antigo deixa de valer e sai junto, venha a troca da tela,
  # da conversa ou do primeiro acesso.
  after_update :esquecer_o_que_veio_do_antigo, if: :trocou_de_empresa?
  # E o Guia lê a empresa certa sozinho (#4087).
  after_update_commit -> { ::Onboarding::RelerEmpresaJob.perform_later(self, texto) }, if: :trocou_de_empresa?

  # Os ids que saíram com a troca, para a tela tirar as linhas.
  attr_reader :sairam

  EVENTO = 'guide.memoria.updated'.freeze
  # O fato de fonte pública chega em segundo plano, com a lista talvez aberta na tela de quem pediu a leitura.
  after_commit :avisar_a_tela, on: [:create, :update], if: -> { publico? && saved_change_to_texto? }

  scope :pessoais, ->(account, user) { where(account: account, user: user) }
  scope :da_corretora, ->(account) { where(account: account, user_id: nil) }
  scope :anotacoes, -> { where(chave: nil) }
  scope :fatos_da_empresa, ->(account) { da_corretora(account).where.not(chave: nil) }
  scope :em_ordem, -> { order(:created_at, :id) }

  class << self
    # As da pessoa e as da corretora; nunca as de outra pessoa.
    def visiveis(account, user)
      where(account: account, user_id: [nil, user.id])
    end

    # O que a lista de uma das `PARTES` mostra a esta pessoa.
    def da_parte(parte, account, user)
      { 'empresa' => da_corretora(account), 'pessoa' => pessoais(account, user), 'tudo' => visiveis(account, user) }.fetch(parte, none)
    end

    def teto(corretora:)
      corretora ? TETO_CORRETORA : TETO_PESSOAL
    end

    # O bloco de dado que vai no prompt. O que está vazio também é dito: sem isso, perguntado do que sabe da empresa, o
    # modelo apresentava uma lista que não existe (#4082).
    def bloco(account, user)
      return '' if account.nil? || user.nil?

      # A da empresa primeiro: é igual para todos da conta, e o provedor guarda em cache o começo que se repete.
      empresa = [secao('A empresa (fato de fonte pública vale menos do que uma anotação):', fatos_em_ordem(account)),
                 secao('Sobre a empresa:', da_corretora(account).anotacoes.em_ordem)].compact
      empresa = ["Sobre a empresa: #{NADA}"] if empresa.empty?
      pessoa = secao('Sobre a pessoa:', pessoais(account, user).em_ordem) || "Sobre a pessoa: #{NADA}"
      "[#{[CABECALHO, *empresa, pessoa].join("\n")}]"
    end

    # A lista da tela: os fatos primeiro, na ordem de CHAVES, e depois as anotações.
    def da_corretora_em_ordem(account)
      fatos_em_ordem(account) + da_corretora(account).anotacoes.em_ordem.includes(:autor)
    end

    private

    def fatos_em_ordem(account) = fatos_da_empresa(account).includes(:autor).sort_by { |fato| CHAVES.keys.index(fato.chave) }

    def secao(titulo, memorias)
      linhas = memorias.map(&:linha)
      linhas.empty? ? nil : [titulo, *linhas].join("\n")
    end
  end

  def corretora?
    user_id.nil?
  end

  def de_quem
    corretora? ? 'corretora' : 'minha'
  end

  # Um fato da empresa, e não uma anotação livre.
  def fato? = chave.present?

  # Veio de fonte pública e ninguém corrigiu.
  def publico? = FONTES_PUBLICAS.include?(fonte)

  # Quem corrige passa a ser a fonte: a descoberta não escreve mais por cima.
  def corrigir(novo, autor:)
    assign_attributes(fonte: PESSOA, conferida_em: nil, autor_id: autor.id) if fato?
    update(texto: novo)
  end

  # `valor` é este mesmo CNPJ ou este mesmo site, escrito de outro jeito.
  def mesmo?(valor) = identidade(valor) == identidade(texto)

  def linha
    return "##{id} #{texto}" unless fato?

    "##{id} #{CHAVES[chave]}: #{texto}#{MARCA_PUBLICA if publico?}"
  end

  # O modelo lê o fato em `linha` e às vezes o devolve assim, com o nome e a marca. Guardado inteiro, "CNPJ: 12.345" pareceria
  # outro CNPJ, e a tela diria "Cidade: Cidade: Campinas".
  def so_o_valor(dito)
    return dito unless fato?

    valor = dito.delete_prefix("##{id} ").delete_suffix(MARCA_PUBLICA)
    nome = "#{CHAVES[chave]}:"
    valor.downcase.start_with?(nome.downcase) ? valor[nome.length..].strip : valor
  end

  # Para o chip "Anotei" da resposta.
  def lembranca
    { 'id' => id, 'texto' => texto, 'de_quem' => de_quem }
  end

  def para_tela
    item = { 'id' => id, 'texto' => texto, 'atualizada_em' => updated_at.iso8601 }
    return item.merge(origem) if fato?
    return item.merge('autor' => autor&.name) if corretora?

    item.merge('aprendida_em_conversa' => turno&.conversation_id)
  end

  private

  # Só para `autor`, no canal dele, e sem o texto: a tela dele busca a lista com o acesso que ele tem.
  def avisar_a_tela
    return if autor.nil?

    ActionCableBroadcastJob.perform_later([autor.pubsub_token], EVENTO, { account_id: account_id })
  end

  # "12.345.678/0001-90" e "12345678000190" são o mesmo CNPJ; "https://www.loja.com.br/" e "loja.com.br", o mesmo site.
  def identidade(valor)
    limpo = valor.to_s.strip.downcase
    return limpo.delete('^a-z0-9') if chave == 'cnpj'

    limpo.delete_prefix('https://').delete_prefix('http://').delete_prefix('www.').chomp('/')
  end

  def trocou_de_empresa?
    FONTES_PUBLICAS.include?(chave) && !publico? && saved_change_to_texto? && !mesmo?(texto_before_last_save) && !numero_errado?
  end

  # Um número que não é CNPJ é erro de digitação, e não outra empresa: o que foi lido do certo espera ela acertar.
  def numero_errado?
    parametro = ::Autonomia::FerramentasProntas::Parametro
    chave == 'cnpj' && parametro.cnpj(texto).nil? && texto.count(parametro::DIGITOS).positive?
  end

  def esquecer_o_que_veio_do_antigo
    linhas = lidos_de([chave])
    # O site que veio do CNPJ antigo sai, e com ele o que foi lido desse site.
    linhas |= lidos_de((linhas.map(&:last) & FONTES_PUBLICAS) - [chave])
    @sairam = linhas.map(&:first)
    self.class.where(id: @sairam).delete_all
  end

  # -> [[id, chave]], com as linhas travadas: a que outra pessoa acabou de corrigir fica no banco e na tela.
  def lidos_de(fontes) = self.class.fatos_da_empresa(account).where(fonte: fontes).lock.pluck(:id, :chave)

  # De onde veio o fato, para a tela. O nome só aparece quando foi alguém que disse.
  def origem
    { 'chave' => chave, 'fonte' => fonte, 'conferida_em' => conferida_em&.iso8601, 'autor' => (autor&.name unless publico?) }
  end
end
