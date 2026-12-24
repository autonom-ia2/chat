# O toque da corretora em "Mandar seguros para Marina" (#4145), na conversa e na ficha.
#
# Recusas (Carteira::MeusSeguros não manda nada): `falta_dado`, a ficha não tem nada que a página possa perguntar a quem abre, e
# a tela pede o CPF; `cpf_invalido`; `sem_telefone`, não há conversa nem celular para mandar.
class Carteira::MeusSeguros::Mandar
  FILA_FORA = [Redis::BaseError, RedisClient::Error, ConnectionPool::TimeoutError].freeze

  # conversa: o número da que está aberta na tela, ou nil.
  def initialize(contato, user:, conversa: nil)
    @contato = contato
    @user = user
    @caminho = Carteira::MeusSeguros::Caminho.new(contato, user: user, aberta: conversa)
  end

  # -> o endereço para abrir o WhatsApp de quem atende, ou nil quando o link já saiu.
  def call(cpf: nil)
    guardar(cpf) if cpf.present?
    recusar('falta_dado') if falta_dado?

    endereco = enviar
    adiantar_leituras
    endereco
  end

  # Nenhum link desta pessoa abre mais, em nenhum aparelho.
  def cancelar
    links.update_all(cancelado_em: Time.current, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def para_a_tela
    return { aparece: false } if Carteira::MeusSeguros::Seguros.new(@contato).vazio?

    { aparece: true, nome: Carteira::MeusSeguros.primeiro_nome(@contato), faltaDado: falta_dado?, peloMeu: pelo_meu, ultimo: ultimo }
  end

  private

  def enviar
    envio = Carteira::MeusSeguros::Envio.new(@contato, user: @user)
    case @caminho.qual
    when Carteira::MeusSeguros::Caminho::CONVERSA then envio.na_conversa(@caminho.conversa)
    when Carteira::MeusSeguros::Caminho::MODELO then envio.pelo_modelo(@caminho.conversa_do_modelo, @caminho.pronto)
    else return pelo_meu_whatsapp(envio)
    end
    nil
  end

  def guardar(cpf)
    numero = Relacionamentos::NumeroDeDocumento.new(cpf)
    recusar('cpf_invalido') unless numero.valido? && numero.cpf?
    Relacionamentos::Documentos.new(@contato.account).guardar(@contato, cpf)
  end

  # O PDF que a corretora acabou de guardar já vai lido quando o cliente abrir o link. Depois de o link existir: sem agente na conta,
  # é ele que libera a leitura (Carteira::Coberturas.pode_ler?). Com a fila fora do ar, o link já saiu, e dizer que não saiu faria a
  # corretora mandar outro: a página pede a mesma leitura quando o cliente abrir.
  def adiantar_leituras
    seguros = Carteira::MeusSeguros::Seguros.new(@contato)
    seguros.pedir_leituras(seguros.da_ficha)
  rescue *FILA_FORA => e
    Rails.logger.warn("[carteira][meus_seguros] account_id=#{@contato.account_id} leitura_nao_adiantada #{e.class}")
  end

  def falta_dado?
    Carteira::MeusSeguros::Entrada.new(Carteira::LinkDosSeguros.new(account: @contato.account, contact: @contato)).pergunta.nil?
  end

  def pelo_meu_whatsapp(envio)
    recusar('sem_telefone') if @contato.phone_number.blank?
    envio.pelo_meu_whatsapp
  end

  def pelo_meu
    return unless @caminho.qual == Carteira::MeusSeguros::Caminho::MEU_WHATSAPP

    @caminho.conversa ? 'fora_da_janela' : 'sem_conversa'
  end

  def links = Carteira::LinkDosSeguros.nao_cancelados.where(account_id: @contato.account_id, contact_id: @contato.id)

  # O que aconteceu por último com os links que valem: abrir vence mandar.
  def ultimo
    valem = links.que_valem
    aberto = valem.maximum(:aberto_em)
    return { como: 'aberto', quando: aberto.to_i } if aberto

    link = valem.order(:id).last
    { como: link.enviado_em ? 'enviado' : 'criado', quando: link.created_at.to_i } if link
  end

  def recusar(codigo)
    raise CustomExceptions::CarteiraRecusa, codigo
  end
end
