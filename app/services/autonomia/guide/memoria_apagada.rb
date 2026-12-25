# Apagar com volta (#4082): o dado sai do banco no toque, e nada dele fica guardado aqui. Quem apagou recebe um comprovante
# cifrado, preso à conta, à pessoa e ao dado, e é só com ele que o "Desfazer" devolve a anotação igual: mesmo número, texto,
# origem, autor e datas.
class Autonomia::Guide::MemoriaApagada
  MEMORIA = ::Autonomia::Guide::Memoria
  DOMINIO = 'autonomia/guia/memoria_apagada'.freeze
  VALIDADE = 1.week
  CAMPOS = %w[id account_id user_id autor_id turno_id texto chave fonte].freeze
  DATAS = %w[conferida_em created_at updated_at].freeze

  class << self
    # -> o comprovante.
    def apagar(memoria, user:)
      memoria.with_lock do
        comprovante = cifra.encrypt_and_sign(campos_de(memoria).merge('quem' => user.id), expires_in: VALIDADE)
        memoria.destroy!
        comprovante
      end
    end

    # -> nil quando não é um comprovante desta pessoa, nesta conta.
    def abrir(comprovante, account:, user:)
      campos = cifra.decrypt_and_verify(comprovante.to_s)
      new(campos) if campos && campos.values_at('account_id', 'quem') == [account.id, user.id]
    rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature
      nil
    end

    private

    def campos_de(memoria)
      datas = memoria.slice(*DATAS).transform_values { |data| data&.iso8601(6) }
      memoria.slice(*CAMPOS).merge(datas, 'lido_de' => lido_de(memoria), 'apagada_em' => Time.current.iso8601(6))
    end

    # O CNPJ ou o site de onde o fato veio (e o CNPJ de onde veio esse site): trocado depois, o fato é de outra empresa.
    # Vazio quando a fonte já tinha sido apagada.
    def lido_de(memoria)
      fontes = {}
      while memoria&.publico? && memoria.chave != memoria.fonte && !fontes.key?(memoria.fonte)
        fonte = memoria.fonte
        memoria = MEMORIA.fatos_da_empresa(memoria.account_id).find_by(chave: fonte)
        fontes[fonte] = memoria&.texto
      end
      fontes.compact
    end

    def cifra
      chave = Rails.application.key_generator.generate_key(DOMINIO, ActiveSupport::MessageEncryptor.key_len)
      ActiveSupport::MessageEncryptor.new(chave, serializer: JSON)
    end
  end

  def initialize(campos)
    @campos = campos
  end

  def corretora? = @campos['user_id'].nil?

  # -> a anotação que vale agora: a que voltou, ou a mais nova, se alguém já gravou o mesmo dado. nil quando ela era da
  # empresa que a conta não é mais.
  def devolver
    MEMORIA.transaction(requires_new: true) do
      # A releitura da empresa trava a conta antes das linhas. Aqui também a conta vem primeiro, para um não prender o outro.
      Account.lock('FOR KEY SHARE').find(@campos['account_id'])
      a_de_agora || (recriar unless de_outra_empresa?)
    end
  rescue ActiveRecord::RecordNotUnique
    a_de_agora
  end

  private

  def a_de_agora
    da_conta = MEMORIA.where(account_id: @campos['account_id'])
    da_conta.find_by(id: @campos['id']) || (fatos.find_by(chave: @campos['chave']) if @campos['chave'])
  end

  def recriar
    turno_id = @campos['turno_id'] if ::Autonomia::Guide::Turno.exists?(id: @campos['turno_id'])
    MEMORIA.create!(@campos.slice(*CAMPOS, *DATAS).merge('turno_id' => turno_id))
  end

  # Sem CNPJ (ou site) agora, não há outra empresa: ela pode ter apagado os dois e estar trazendo de volta um por um.
  # Com a linha travada, a troca que está no meio termina antes. Só uma: a troca do CNPJ trava as duas na ordem dela.
  def de_outra_empresa?
    return trocou_depois? if @campos['lido_de'].empty?

    travada = nil
    @campos['lido_de'].any? do |chave, texto|
      atual = (travada ? fatos : fatos.lock).find_by(chave: chave)
      travada ||= atual
      atual.present? && !atual.mesmo?(texto)
    end
  end

  # Sem a fonte para comparar: o CNPJ ou o site que alguém escreveu depois é de outra empresa. O que voltou com o Desfazer
  # traz a data de antes.
  def trocou_depois?
    return false if [MEMORIA::PESSOA, @campos['chave']].include?(@campos['fonte'])

    fatos.where(chave: MEMORIA::FONTES_PUBLICAS).exists?(updated_at: Time.zone.parse(@campos['apagada_em'])..)
  end

  def fatos = MEMORIA.fatos_da_empresa(@campos['account_id'])
end
