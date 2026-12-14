# Ouvir uma ligação em andamento (#3890): quem supervisiona ouve o cliente e quem atende, sem falar. Vale para as
# ligações das caixas WAHA (pessoa ou agente de IA) e para as da API oficial atendidas pela agente pela porta. A caixa
# oficial com pessoa atendendo fica para a #3891: o som dela vai direto do navegador para a Meta, sem passar por nós.
#
# Quem pode: o administrador e quem tem a chave `call_listen` na função (só o administrador a entrega), e só nas caixas
# que a pessoa vê. Até MAXIMO ouvintes por ligação; o motor também conta e recusa o que passar.
#
# O som vem do motor (ou da porta) num socket só de saída: PCM 16 kHz estéreo, o cliente à esquerda e quem atende à
# direita (FORMATO). O pedido devolve o endereço com uma senha de uso único (Waha::Ligacoes::TokenDoAudio, lado
# "listen") e escreve `listen` no histórico de auditoria; a saída (`listen_end`) vem pelo Waha::Ligacoes::Ouvintes.
class Waha::Ligacoes::Escuta
  CHAVE_DA_FUNCAO = 'call_listen'.freeze
  MAXIMO = 3
  OUVIU = 'listen'.freeze
  FORMATO = { taxa: 16_000, canais: 2, esquerdo: 'cliente', direito: 'atendente', quadro_ms: 60 }.freeze
  EM_CURSO = 'in_progress'.freeze

  # A recusa, com o código que a tela traduz e o status HTTP.
  class Recusa < StandardError
    attr_reader :codigo, :status, :dados

    def initialize(codigo, status, **dados)
      super(codigo)
      @codigo = codigo
      @status = status
      @dados = dados
    end
  end

  def self.pode?(account_user)
    account_user.present? && account_user.permission_granted?(CHAVE_DA_FUNCAO)
  end

  # As caixas que a pessoa vê: todas, para o administrador; senão, as caixas de que ela é membro.
  def self.caixas(account_user)
    return account_user.account.inboxes.select(:id) if account_user.administrator?

    account_user.user.inboxes.where(account_id: account_user.account_id).select(:id)
  end

  # As ligações que a pessoa alcança: das caixas que ela vê e, nelas, só das conversas que o funil dela deixa ver
  # (Crm::Access::ConversationScope, a mesma regra da lista de conversas).
  def self.alcance(account_user)
    ligacoes = account_user.account.calls.da_agente_de_voz.where(inbox_id: caixas(account_user)).joins(:conversation)
    Crm::Access::ConversationScope.new(user: account_user.user, account: account_user.account, account_user: account_user).apply(ligacoes)
  end

  # As ligações em andamento que a pessoa pode ouvir (vazio sem a chave).
  def self.em_andamento(account_user)
    return Call.none unless pode?(account_user)

    alcance(account_user).where(status: EM_CURSO)
  end

  # O motor da ligação deixa ouvir. Na caixa oficial, só a ligação da agente, que passa pela porta.
  def self.recurso?(call)
    return da_agente?(call) && Whatsapp::Ligacoes::PortaOficial.na_conta?(call.account) && Whatsapp::Ligacoes::SaudeDaPorta.ouve? if call.whatsapp?

    Waha::Ligacoes::Motor.new(call.inbox).ouve?
  end

  def self.da_agente?(call)
    call.meta.to_h[Waha::Ligacoes::Ia::Atendimento::MARCA].present?
  end

  # Uma linha da faixa "Em ligação agora": quem liga, quem atende, quem ouve e se dá para ouvir.
  def self.dados(call)
    { id: call.id, conversation_display_id: call.conversation&.display_id, inbox_id: call.inbox_id, inbox_name: call.inbox.name,
      started_at: call.started_at&.to_i, em_espera_desde: call.meta.to_h[Waha::Ligacoes::Espera::CHAVE],
      cliente: { nome: call.contact&.name, avatar: call.contact&.avatar_url },
      atende: quem_atende(call), ouvintes: Waha::Ligacoes::Ouvintes.dados(call), ouvir: ouvir(call) }
  end

  # 'pode', 'lotada' ou 'sem_recurso'.
  def self.ouvir(call)
    return 'sem_recurso' unless recurso?(call)

    Waha::Ligacoes::Ouvintes.de(call).size >= MAXIMO ? 'lotada' : 'pode'
  end

  def self.quem_atende(call)
    return { tipo: 'pessoa', user_id: call.accepted_by_agent_id, nome: call.accepted_by_agent.available_name } if call.accepted_by_agent

    { tipo: 'agente_ia', nome: Waha::Ligacoes::Ia::Atendimento.nome_na_linha(call) } if da_agente?(call)
  end

  def initialize(call:, account_user:, remote_address: nil)
    @call = call
    @account_user = account_user
    @remote_address = remote_address
  end

  # -> { audio_url:, ouvinte:, formato: }. A mesma pessoa pedindo de novo (outra aba, ou voltando depois de cair)
  # substitui o socket dela no motor e não conta de novo no limite.
  def pedir!
    raise Recusa.new('ligacao_acabou', :conflict) if @call.terminal?
    raise Recusa.new('nao_atendida', :conflict) unless @call.in_progress?
    raise Recusa.new('sem_recurso', :unprocessable_entity) unless self.class.recurso?(@call)

    outros = Waha::Ligacoes::Ouvintes.de(@call).reject { |ouvinte| ouvinte['id'] == ouvinte_id }
    raise Recusa.new('lotada', :conflict, ouvintes: outros.pluck('nome')) if outros.size >= MAXIMO

    url = Waha::Ligacoes::Motor.da_ligacao(@call).endereco_do_audio(@call.provider_call_id, ouvinte: ouvinte_id)
    auditar!
    { audio_url: url, ouvinte: ouvinte_id, formato: FORMATO }
  end

  private

  def ouvinte_id
    @ouvinte_id ||= Waha::Ligacoes::Ouvintes.id_de(@account_user.user)
  end

  # Sem o histórico, ninguém ouve: ele é a proteção de quem é ouvido.
  def auditar!
    atende = self.class.quem_atende(@call).to_h
    Enterprise::AuditLog.create!(auditable: @call, action: OUVIU, user: @account_user.user, associated: @call.account,
                                 remote_address: @remote_address,
                                 audited_changes: { 'conversation_id' => @call.conversation_id,
                                                    'display_id' => @call.conversation&.display_id,
                                                    'inbox_id' => @call.inbox_id, 'atende' => atende[:nome],
                                                    'atende_tipo' => atende[:tipo] })
  end
end
