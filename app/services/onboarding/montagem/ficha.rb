# O que o primeiro acesso já sabe e a pessoa vai reencontrar quando voltar (#4087): a empresa e a proposta montada, com o
# horário que ainda não tem caixa. O que foi montado de verdade mora nas tabelas de sempre; aqui fica só o que não tem
# lugar nelas. O texto do site não é guardado na conta: é de terceiro e só serve à proposta (Redis, 1 dia).
class Onboarding::Montagem::Ficha
  CHAVE = 'primeiros_passos'.freeze
  DO_SITE = %w[descricao trecho].freeze
  DA_EMPRESA = %w[nome atividade cidade uf cnpj site conta].freeze

  # `recusas`: quantas havia quando o pedido entrou na fila; sem ela, as de agora.
  def initialize(account, recusas: nil)
    @account = account
    @recusas = recusas || self.recusas
  end

  # Cada "não é a minha" conta uma: o que foi pedido antes dela não vale mais.
  def recusas
    dados['recusas'].to_i
  end

  # O pedido é de antes do último "não é a minha": nada dele vale mais. A conta precisa estar travada.
  def atrasada?
    recusas != @recusas
  end

  # Quem é a empresa, sem o texto do site.
  def identidade
    dados['empresa']
  end

  def empresa
    dados['empresa']&.merge(do_site)
  end

  def proposta
    dados['proposta']
  end

  # O ramo, quando a empresa é a que a pessoa contou com as próprias palavras. Montada sem IA, não há ramo: valem as palavras.
  def contado
    proposta['ramo'].presence || palavras_dela if proposta && identidade.to_h.key?('conta')
  end

  # As etiquetas que o Guia criou, para a correção tirar só as dele.
  def etiquetas_criadas
    Array(dados['etiquetas']).dup
  end

  # { id da caixa que conectou => o horário que o Guia pôs nela, ou nil se ela já tinha o seu }
  def horarios_das_caixas
    dados['caixas'].to_h
  end

  def guardar_horario_da_caixa(id, horario)
    guardar { |atual| atual.merge('caixas' => atual['caixas'].to_h.merge(id.to_s => horario)) }
  end

  # A pessoa disse que a empresa achada não é a dela, e ainda não disse qual é.
  def recusou?
    dados['recusou'] == true
  end

  def recusar_empresa
    guardar { |atual| atual.except('empresa', 'proposta').merge('recusou' => true, 'recusas' => atual['recusas'].to_i + 1) }
    @recusas = dados['recusas'].to_i
    guardar_candidatas([])
  end

  # Empresa nova: a proposta que havia era de outra. A busca que começou antes de um "não é a minha" chega tarde e não vale.
  # O bloco roda junto, só quando a empresa entrou.
  def guardar_empresa(empresa)
    empresa = empresa.to_h.stringify_keys.compact_blank
    @account.with_lock do
      next if atrasada?

      guardar { |atual| atual.except('proposta', 'recusou').merge('empresa' => empresa.slice(*DA_EMPRESA)) }
      Redis::Alfred.set(chave('site'), empresa.slice(*DO_SITE).to_json, ex: 1.day.to_i)
      yield if block_given?
    end
  end

  # As que a pergunta "Qual é a sua empresa?" mostrou, para entender a resposta dela.
  def candidatas
    ler(chave('candidatas')) || []
  end

  def guardar_candidatas(candidatas)
    candidatas = candidatas.map { |candidata| candidata.to_h.stringify_keys.slice(*DA_EMPRESA) }
    @account.with_lock do
      Redis::Alfred.set(chave('candidatas'), candidatas.to_json, ex: 1.day.to_i) unless atrasada?
    end
  end

  def guardar_proposta(proposta)
    guardar { |atual| atual.merge('proposta' => proposta) }
  end

  def guardar_etiquetas(ids)
    guardar { |atual| atual.merge('etiquetas' => ids) }
  end

  private

  # O CNPJ (nenhuma letra) ou o endereço que não abriu, sozinho, não diz o que a empresa vende.
  def palavras_dela
    conta = identidade['conta']
    conta unless conta.upcase == conta.downcase || Onboarding::Empresa::Site.dominio_de(conta)
  end

  def dados
    @account.custom_attributes.to_h[CHAVE].to_h
  end

  # Trava a linha: custom_attributes guarda outras coisas da conta, e duas escritas ao mesmo tempo perderiam uma.
  def guardar
    @account.with_lock do
      @account.update!(custom_attributes: @account.custom_attributes.to_h.merge(CHAVE => yield(dados)))
    end
  end

  def do_site
    ler(chave('site')) || {}
  end

  def ler(chave)
    texto = Redis::Alfred.get(chave)
    JSON.parse(texto) if texto.present?
  end

  def chave(nome)
    "onboarding:primeiros_passos:#{@account.id}:#{nome}"
  end
end
