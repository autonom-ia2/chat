# O nome de quem foi marcado numa mensagem que CHEGA do WhatsApp, em grupo da caixa WAHA comum (#3329): a recebida e a que a
# equipe mandou pelo celular da caixa, que volta como eco (Waha::EcoDoCelular). A escrita no painel não passa por aqui.
#
# O conector não manda a lista de marcados. O texto traz `@` e os dígitos do código da pessoa, ou do telefone dela:
#   content: "@100000000000002 pode ver?"
#   content_attributes.whatsapp_mentions: [{ "id" => "100000000000002@lid", "text" => "@Ana Souza" }]
# O `content` fica como chegou, porque é ele que as IAs, as automações, os webhooks e a busca leem. A tela troca os dígitos
# do `id` pelo `text` na leitura (marcar-no-grupo/marcacoes.js, `comNomes`). Na mensagem escrita no PAINEL a mesma chave acompanha um
# `content` que já tem o nome (Waha::MarcacaoNoGrupo).
#
# Só vira nome o número que é de alguém do grupo. O resto do texto não é interpretado.
#
# O motor nunca é chamado no recebimento nem na tela: quem pergunta é o Waha::MarcacaoRecebidaJob, e só quando o texto tem
# `@` e dígitos. A lista guardada por 5 minutos (Waha::PessoasDoGrupo) serve a todas as mensagens do grupo. Sem ela, uma
# mensagem pergunta e as outras esperam a resposta dela, que também vale por 1 minuto quando o motor falha: grupo
# movimentado com o motor fora do ar faz 1 tentativa por minuto. Quem não consegue o nome fica com o número.
#
# A gravação é só para a tela: não passa pelos callbacks da mensagem, e nada além do painel aberto fica sabendo.
class Waha::MarcacaoRecebida
  # Outra mensagem do grupo está perguntando ao motor: o job espera a resposta dela.
  class SemVaga < StandardError; end

  # O painel recebe primeiro a mensagem, depois o nome.
  ESPERA = 2.seconds
  VALIDADE_DA_BUSCA = 1.minute
  # Mais que os prazos do motor somados e menos que as tentativas do job: se quem perguntava morreu, outra mensagem pergunta.
  PRAZO_DE_QUEM_BUSCA = 20.seconds
  BUSCANDO = 'buscando'.freeze
  ARROBA = Waha::MarcacaoNoGrupo::ARROBA
  TELEFONE = 'c.us'.freeze
  # Dentro do nome, o painel leria estes sinais como formatação ou link. É a lista do marcacoes.js, no formato do `String#tr`.
  SINAIS_DO_TEXTO = '*_~`[]<>{}|\\\\'.freeze

  class << self
    # Callback de Message (config/initializers/whatsapp_rich_native.rb).
    def after_commit(message)
      procurar(message)
    end

    # Também chamado quando a pessoa edita a mensagem (Waha::RichNative::Inbound::Edit).
    def procurar(message)
      Waha::MarcacaoRecebidaJob.set(wait: ESPERA).perform_later(message.id) if procurar?(message)
    rescue StandardError => e
      # A mensagem já está gravada: uma falha da fila aqui viraria erro para o conector, que criaria a mensagem de novo.
      Rails.logger.error("[waha] marcação recebida (gatilho) #{e.class}")
    end

    # Recebida, ou mandada pelo celular. A marca do autor do eco só existe quando foi o conector que criou a mensagem.
    def do_whatsapp?(message)
      message.incoming? || (message.outgoing? && message.content_attributes.to_h.key?(Waha::EcoDoCelular::CHAVE))
    end

    def procurar?(message)
      do_whatsapp?(message) && !message.private? && !message.content_attributes.to_h['history_import'] &&
        numeros(message.content).any? && Waha::MarcacaoNoGrupo.vale?(message.conversation)
    end

    # Os dígitos de cada "@100000000000002" do texto. Não conta o que está colado em letra ou número, como num e-mail.
    def numeros(texto)
      texto.to_s.split(ARROBA, -1).each_cons(2).filter_map { |antes, depois| numero(antes, depois) }.uniq
    end

    private

    def numero(antes, depois)
      digitos = depois.each_char.take_while { |caractere| Waha::RichNative.digits?(caractere) }.join
      return unless Waha::MarcacaoNoGrupo::DIGITOS[Waha::MarcacaoNoGrupo::LID].cover?(digitos.length)

      digitos if [antes[-1], depois[digitos.length]].compact.none? { |vizinho| Waha::MarcacaoNoGrupo.letra_ou_numero?(vizinho) }
    end
  end

  def initialize(message)
    @message = message
    @grupo = Waha::PessoasDoGrupo.new(message.conversation) if self.class.procurar?(message)
  end

  def gravar
    avisar_a_tela if @grupo && pessoas.any? && gravou?
  end

  private

  # Com a mensagem travada e relida: ela pode ter sido editada, apagada ou reagida enquanto o motor respondia.
  def gravou?
    @message.with_lock do
      antes = Waha::MarcacaoNoGrupo.na_mensagem(@message)
      depois = (marcacoes + antes).uniq { |marcacao| marcacao['id'] }
      next false if depois == antes

      atributos = @message.content_attributes.to_h.merge(Waha::MarcacaoNoGrupo::CHAVE => depois)
      @message.update_column(:content_attributes, atributos) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def avisar_a_tela
    evento = Events::Base.new(Events::Types::MESSAGE_UPDATED, Time.zone.now, message: @message, previous_changes: {})
    ActionCableListener.instance.message_updated(evento)
  end

  def marcacoes
    self.class.numeros(@message.content).filter_map do |digitos|
      pessoa = por_numero[digitos]
      nome = nome_de(pessoa) if pessoa
      { 'id' => codigo(digitos, pessoa), 'text' => "#{ARROBA}#{nome}" } if nome
    end
  end

  # { dígitos do código ou do telefone => pessoa }
  def por_numero
    @por_numero ||= pessoas.each_with_object({}) do |pessoa, indice|
      [pessoa[:id].split(ARROBA).first, pessoa[:phone_number].to_s.delete_prefix('+')].each { |digitos| indice[digitos] ||= pessoa }
    end
  end

  # O `id` começa com os dígitos que estão no texto: é por eles que a tela acha a pessoa.
  def codigo(digitos, pessoa)
    pessoa[:id].start_with?("#{digitos}#{ARROBA}") ? pessoa[:id] : "#{digitos}#{ARROBA}#{TELEFONE}"
  end

  def nome_de(pessoa)
    telefone = pessoa[:phone_number].to_s.delete_prefix('+').presence
    pessoa[:name].to_s.tr(SINAIS_DO_TEXTO, ' ').squish.presence || telefone&.then { |digitos| Waha::NomeAutomatico.telefone(digitos) }
  end

  def pessoas
    @pessoas ||= @grupo.guardadas || da_ultima_busca || buscar
  end

  def da_ultima_busca
    ultima = Rails.cache.read(chave_da_busca)
    raise SemVaga if ultima == BUSCANDO

    ultima
  end

  def buscar
    raise SemVaga unless Rails.cache.write(chave_da_busca, BUSCANDO, unless_exist: true, expires_in: PRAZO_DE_QUEM_BUSCA)

    do_motor.tap { |achadas| Rails.cache.write(chave_da_busca, achadas, expires_in: VALIDADE_DA_BUSCA) }
  end

  def do_motor
    @grupo.todas
  rescue Waha::PessoasDoGrupo::SemResposta => e
    Rails.logger.warn("[waha] marcação recebida sem a lista do grupo conversation=#{@message.conversation_id} #{e.message}")
    []
  end

  # v2: a mesma lista de Waha::PessoasDoGrupo#chave, com o nome que a conversa mostra (#3743).
  def chave_da_busca
    "waha/marcacao_recebida/v2/#{@message.inbox_id}/#{@message.conversation.contact.identifier}"
  end
end
