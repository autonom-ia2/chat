# MEMÓRIA SOB DEMANDA (#3824, PR 2): a ferramenta com que o agente busca, no histórico do cliente, o que ficou fora da
# janela do turno: o que veio antes nesta conversa, as outras conversas do mesmo contato na conta (12 meses) e o que foi
# dito nas ligações. Quem acha e monta a resposta é `HistoricoDoCliente` (PR 1); aqui só a porta.
#
# QUEM RECEBE (`com_historico`, lido por `Agent#ferramentas_nativas`): com a Fase 2 e a flag `memoria_sob_demanda` da
# conta, só o agente que fala com o cliente: o principal, o contratado e a Lia (PR 2b; decisão do Rodrigo em 13/12/2026:
# só no texto, sem mexer na instrução dela; o preço velho que ela citar passa pela `ConferenciaDePrecos` quando há
# cotação na conversa, e pelo aviso da saída sempre). Ficam de fora:
# - o agente interno, e com ele o ajudante (tema 14: o ajudante é sempre interno, `Specialist#motivo_do_ajudante`);
# - o Guia da Plataforma (`system_key`; o Registry também só dá a ele as do Guia);
# - o especialista, que só usa os slugs do próprio `tool_slugs`, e o slug não é aceito ali nem em `native_tool_slugs`
#   (`Registry::PELA_FLAG`): a ferramenta entra só pela flag, como a agenda entra pela página;
# - o Copiloto, que roda o mesmo agente sem a instrução do atendimento (`Answerer#ferramentas_do_atendimento`);
# - a ligação da Lia (`Voz::Ferramentas::DoModelo`): ela tem a ferramenta só no texto;
# - a conversa em grupo (`Answerer#fora_do_atendimento?`);
# - o agente que já tem uma ferramenta própria com o slug `consultar_historico` (a dele ganha).
#
# NA LIGAÇÃO (PR 3): a mesma ferramenta, pelo backend do GPT-Live e pela Realtime (Voz::Ferramentas), com o teto da voz
# (~2 mil caracteres, o que a agente consegue dizer) e o rastro no meta da ligação (CONSULTAS_NA_LIGACAO: ids, contagens,
# o tempo e a queda, nunca a pergunta nem o texto), ao lado das consultas à base. A janela fica vazia: a ligação não
# passa ao modelo os ids do que ele já leu, e repetir um trecho que ele já tem é melhor que perder um que não tem.
#
# No Testar (o Playground, sem conversa) ela aparece como no atendimento (régua do #2918), e a resposta diz que ali
# não há cliente. Só lê: nada escreve, e a pergunta do modelo nunca vai ao log (`args_registraveis` vazio).
class Autonomia::Agents::Tools::Native::ConsultarHistorico < Autonomia::Agents::Tools::Native::Base
  SLUG = 'consultar_historico'.freeze
  FLAG = 'memoria_sob_demanda'.freeze
  CONSULTAS_NA_LIGACAO = 'consultas_do_historico'.freeze
  CONSULTAS_MAX = 20
  SEM_CLIENTE = 'Este é um teste, sem cliente de verdade: não há histórico para consultar. No atendimento, esta ' \
                'consulta traz o que o cliente já disse em outras conversas e ligações. Siga sem ela e não invente.'.freeze

  class << self
    def escreve? = false

    def slug = SLUG

    def tool_name
      'Consultar histórico do cliente'
    end

    def description
      'Busca o que este cliente já disse ou recebeu antes e que não está nesta conversa: mensagens antigas, outras ' \
        'conversas com ele e ligações, dos últimos 12 meses. Use quando o cliente citar algo de antes (um valor, um ' \
        'combinado, um documento, uma ligação) que você não vê aqui, antes de dizer que não sabe ou de pedir de novo.'
    end

    def params
      [
        { 'name' => 'pergunta', 'type' => 'string', 'required' => true,
          'description' => 'O que procurar, numa frase, com as palavras que ajudam a achar. Ex.: "valor do plano anual ' \
                           'que passamos ao cliente".' },
        { 'name' => 'desde', 'type' => 'string', 'required' => false,
          'description' => 'Primeiro dia a olhar, AAAA-MM-DD, só se o cliente disse quando foi. null olha 12 meses.' },
        { 'name' => 'ate', 'type' => 'string', 'required' => false,
          'description' => 'Último dia a olhar, AAAA-MM-DD, só se o cliente disse quando foi. null vai até hoje.' }
      ]
    end

    def available_for?(agent)
      ligada?(agent.account)
    end

    def ligada?(account)
      account.present? && ::Autonomia::Agents::Fase2.ligada?(account) && account.feature_enabled?(FLAG)
    end

    # As nativas do agente com esta, quando a conta a tem e o agente fala com o cliente (`Agent#ferramentas_nativas`).
    # Uma ferramenta da própria conta com o mesmo slug ganha: dois nomes iguais no pedido derrubariam o turno.
    def com_historico(agent, slugs)
      return slugs unless ligada?(agent.account) && fala_com_o_cliente?(agent)
      return slugs if agent.persisted? && agent.tools.exists?(slug: SLUG)

      (Array(slugs) + [SLUG]).uniq
    end

    def fala_com_o_cliente?(agent)
      !agent.actuation_internal? && agent.config.to_h['system_key'].blank?
    end
  end

  def call
    conversa = delivery&.conversation
    return SEM_CLIENTE if conversa.nil?

    historico = ::Autonomia::Agents::HistoricoDoCliente.new(conversation: conversa, agent: agent, janela: delivery.janela)
    fuso = Crm::Timezone::Resolver.new(account: conversa.account).name_or_default
    resultado = historico.buscar(params['pergunta'].to_s, desde: dia('desde', fuso)&.beginning_of_day,
                                                          ate: dia('ate', fuso)&.end_of_day, teto: teto)
    anotar_na_ligacao(resultado.rastro) if delivery.na_ligacao?
    resultado.saida.to_json
  end

  private

  def teto
    delivery.na_ligacao? ? ::Autonomia::Agents::HistoricoDoCliente::TETO_VOZ : ::Autonomia::Agents::HistoricoDoCliente::TETO_TEXTO
  end

  # O rastro é escrita lateral: a resposta da busca já está pronta e segue sempre, para a ligação não quebrar. Falha do
  # banco (StatementInvalid, que inclui o lock da ligação passar de ESPERA_DO_LOCK; ou a conexão, com o pool esgotado)
  # é esperada e vai só ao log (só a classe). Qualquer outro erro é de código: vai ao rastreador, para não ficar
  # escondido, e a resposta segue do mesmo jeito.
  def anotar_na_ligacao(rastro)
    ::Autonomia::Agents::Voz::RastroNaLigacao.anotar(delivery.ligacao, CONSULTAS_NA_LIGACAO,
                                                     rastro.merge(em: Time.zone.now.to_i), maximo: CONSULTAS_MAX)
  rescue ActiveRecord::StatementInvalid, ActiveRecord::ConnectionNotEstablished => e
    Rails.logger.error("[voz] rastro do historico falhou conv=#{delivery.conversation&.id} erro=#{e.class} causa=#{e.cause&.class}")
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: delivery.conversation&.account).capture_exception
  end

  # O dia no fuso da conta, o mesmo dos trechos (`HistoricoDoCliente#fuso`). Data que não é AAAA-MM-DD vale como não dada: o período só estreita a
  # busca, e os 12 meses continuam o limite.
  def dia(nome, fuso)
    Date.iso8601(params[nome].to_s).in_time_zone(fuso)
  rescue ArgumentError # Date::Error e o fuso desconhecido
    nil
  end
end
