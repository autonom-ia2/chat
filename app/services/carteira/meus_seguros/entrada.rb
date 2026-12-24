# Quem abre "Meus seguros" (#4145). O link pode ter sido encaminhado: na primeira vez em cada aparelho, a página faz UMA
# pergunta que o dono responde de cabeça. A mais fácil que os seguros dele permitem: a data de nascimento, os 4 primeiros
# números do CPF (do CNPJ, no seguro da empresa) ou a placa. Depois do primeiro erro ele pode trocar pela segunda.
#
# - Ficha com seguros de mais de uma pessoa: aparecem só os de quem respondeu. O seguro sem documento, numa ficha sem documento,
#   conta como de outra pessoa: só abre com um dado dele mesmo.
# - Errar dá sempre a mesma resposta: quem tenta adivinhar não descobre nada.
# - Depois de ERROS_SEGUIDOS a conferência para por ESPERA, e a página leva à corretora (`pausa?`). No total de ERROS_DO_LINK o
#   link vence, e o novo só vai para o WhatsApp da ficha.
# - O aparelho reconhecido guarda `donos`, os resumos de quem a resposta confirma (Carteira::MeusSeguros::Aparelho).
class Carteira::MeusSeguros::Entrada
  ERROS_SEGUIDOS = 5
  ESPERA = 1.hour
  ERROS_DO_LINK = 15
  NUMEROS = 4
  ORDEM = %w[nascimento cpf cnpj placa].freeze

  # Um dado que serve de resposta, e de quem ele é.
  Dado = Data.define(:tipo, :valor, :dono)

  def initialize(link)
    @link = link
    @seguros = Carteira::MeusSeguros::Seguros.new(link.contact)
  end

  # -> { tipo:, outra: }, ou nil quando a ficha não tem nada que se possa perguntar.
  def pergunta
    tipos = ORDEM & dados.map(&:tipo)
    { tipo: tipos.first, outra: tipos.second } if tipos.any?
  end

  def pausa? = erros_recentes >= ERROS_SEGUIDOS

  # -> os resumos dos donos que a resposta confirma; nil quando não bate com nenhum.
  def conferir(resposta)
    tipo, valor = resposta.to_h.values_at('tipo', 'valor').map(&:to_s)
    @link.with_lock do
      next if pausa?

      certos = dados.select { |item| item.tipo == tipo && ActiveSupport::SecurityUtils.secure_compare(item.valor, limpo(tipo, valor)) }
      certos.any? ? certos.map { |dado| resumo(dado.dono) }.uniq : errou
    end
  end

  # -> os seguros (relation) de quem respondeu, ou nil quando os resumos não são de ninguém desta ficha.
  def seguros(resumos)
    meus = donos.select { |dono| resumos.include?(resumo(dono)) }
    return if meus.empty?

    @seguros.da_ficha.where(dono_documento: meus.flat_map { |dono| dono == da_ficha ? [dono, nil] : [dono] })
  end

  def linhas(relation) = @seguros.na_tela(relation)

  def pdf(relation, id) = @seguros.com_pdf(relation, id)

  private

  def apolices
    @apolices ||= @seguros.da_ficha.order(fim_vigencia: :desc, id: :desc).to_a
  end

  def da_ficha
    return @da_ficha if defined?(@da_ficha)

    @da_ficha = Relacionamentos::Documentos.new(@link.account).ler(@link.contact)&.valor
  end

  # O seguro sem documento é da pessoa da ficha.
  def dono(apolice) = apolice.dono_documento || da_ficha

  # Pode ter nil: o de um seguro sem documento, numa ficha sem documento.
  def donos
    @donos ||= [*da_ficha, *apolices.map { |apolice| dono(apolice) }].uniq
  end

  def dados
    @dados ||= apolices.flat_map { |apolice| dados_da(apolice) } + donos.compact.map { |documento| numero(documento) }
  end

  # O nascimento é do segurado; o da empresa é de quem dirige, e não diz quem fala por ela.
  def dados_da(apolice)
    dono = dono(apolice)
    nascimento = apolice.segurado_nascimento unless dono && !cpf?(dono)
    [['nascimento', nascimento], ['placa', apolice.placa]].filter_map { |tipo, valor| Dado.new(tipo, valor, dono) if valor.present? }
  end

  def numero(documento) = Dado.new(cpf?(documento) ? 'cpf' : 'cnpj', documento.first(NUMEROS), documento)

  def cpf?(documento) = Relacionamentos::NumeroDeDocumento.guardado(documento).cpf?

  def limpo(tipo, valor) = tipo == 'placa' ? Carteira::ClienteDoNumero.placa(valor) : valor.strip

  def resumo(dono) = Carteira::LinkDosSeguros.digest("#{@link.segredo_digest}:#{dono}")

  def erros_recentes = @link.errou_em && @link.errou_em > ESPERA.ago ? @link.erros : 0

  def errou
    total = @link.erros_no_total + 1
    @link.erros = erros_recentes + 1
    @link.assign_attributes(errou_em: Time.current, erros_no_total: total)
    @link.expira_em = Time.current if total >= ERROS_DO_LINK
    @link.save!
    nil
  end
end
