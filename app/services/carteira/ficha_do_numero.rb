# Os seguros que a ficha deste número mostra ao cliente sem ele dizer nada (#4066; Carteira::ClienteDoNumero, jeito 1): os da ficha
# cujo telefone é o número de quem escreve.
#
# Duas fichas não bastam, e o agente pede o CPF: a que tem um canal em que a própria pessoa informa quem é
# (`de_quem_se_declara?`) e a que tem seguros de mais de um CPF (`de_uma_pessoa_so?`). O seguro que chegou à ficha só pelo e-mail
# não aparece por aqui (Carteira::SoPeloEmail), a não ser que o CPF dele seja o da ficha; os outros dela, sim.
class Carteira::FichaDoNumero
  # O que o agente lê junto dos seguros quando há outro que o cliente não vê.
  OUTRO_A_CONFERIR = 'há outro seguro que a equipe precisa conferir. Não diga que ele está sem seguro nem que não renovou: se a ' \
                     'pergunta depende disso, diga que a equipe já vai responder e passe para ela.'.freeze
  CANAIS_DE_QUEM_SE_DECLARA = %w[Channel::WebWidget Channel::Email].freeze

  def initialize(account, contact_inbox)
    @account = account
    @contact_inbox = contact_inbox
    @na_ficha = Carteira::Apolice.where(account_id: account.id, contact_id: contact_inbox.contact_id)
  end

  # -> relation, ou nil. Só com seguro do último ano: a ficha que só tem os antigos não responde nada, e o CPF pode achar o de agora.
  def seguros
    return @seguros if defined?(@seguros)

    todos = os_dela
    dela = atuais(todos)
    @seguros = (dela if telefone_da_ficha? && dela.exists? && !de_quem_se_declara? && de_uma_pessoa_so?(todos))
  end

  # A ficha só tem seguro que chegou pelo e-mail, e ninguém sabe de que CPF: pedir o CPF não resolve.
  def so_com_a_equipe?
    dela = atuais(@na_ficha)
    telefone_da_ficha? && dela.exists? && dela.where.not(id: Carteira::SoPeloEmail.dos(dela).where(dono_documento: nil).select(:id)).none?
  end

  # -> { atencao: } quando, além dos `mostrados` (relation), a ficha tem um seguro que vale e que chegou só pelo e-mail: ele pode ser
  # a renovação do que venceu. Senão, {}.
  def atencao(mostrados)
    escondidos = Carteira::SoPeloEmail.dos(@na_ficha).where.not(id: mostrados.select(:id))
    return {} unless telefone_da_ficha? && escondidos.exists?(cancelado_em: nil, fim_vigencia: Carteira::Selo.hoje(@account)..)

    { atencao: OUTRO_A_CONFERIR }
  end

  private

  def os_dela
    sem_duvida = Carteira::SoPeloEmail.fora_dos(@na_ficha)
    documento = Relacionamentos::Documentos.new(@account).ler(@contact_inbox.contact)&.valor
    documento ? sem_duvida.or(@na_ficha.where(dono_documento: documento)) : sem_duvida
  end

  def atuais(apolices) = apolices.where(fim_vigencia: Carteira::SegurosParaOAgente.desde(@account)..)

  # Contam também os seguros antigos. O sem dono guardado e o da empresa não contam: quem os pôs nesta ficha foi a corretora.
  def de_uma_pessoa_so?(apolices)
    apolices.where.not(dono_documento: nil).distinct.pluck(:dono_documento)
            .count { |numero| Relacionamentos::NumeroDeDocumento.guardado(numero).cpf? } <= 1
  end

  # O site, o e-mail e a API pública. O WhatsApp por QR Code também é um canal de API, e lá o número é de quem escreve.
  def de_quem_se_declara?
    @contact_inbox.contact.inboxes.includes(:channel).any? do |inbox|
      CANAIS_DE_QUEM_SE_DECLARA.include?(inbox.channel_type) || (inbox.channel.is_a?(Channel::Api) && !inbox.channel.waha_provider?)
    end
  end

  # Com e sem o nono dígito, como o WhatsApp manda o número brasileiro.
  def telefone_da_ficha?
    telefone = @contact_inbox.contact&.phone_number
    telefone.present? && Crm::BookingV2::PhoneLookup.candidates("+#{@contact_inbox.source_id}").include?(telefone)
  end
end
