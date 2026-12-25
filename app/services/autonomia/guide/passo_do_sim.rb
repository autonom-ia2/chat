# O "Sim" do cartão anota o que mudou como o pedido escrito anota (`Contexto::Passos`): a pessoa vê "O que eu fiz", com o
# Desfazer, nos dois caminhos (#4085).
#
# A execução é só deste cartão, mesmo quando o Guia já fez outras coisas na mesma resposta: desfazer a ideia que a pessoa
# aceitou não pode levar junto o que ela tinha pedido. O número dela fica no turno antes de a ação rodar; se o servidor cair
# no meio, a conferência ainda a acha.
class Autonomia::Guide::PassoDoSim
  # No diagnóstico do turno. O `execution_id` dele é o do que foi feito na resposta.
  NO_TURNO = 'execucao_do_sim'.freeze
  # Ao lado dele: que a pessoa desfez, e no que deu. A execução some depois do prazo, e a conversa fica.
  DESFEITO = 'sim_desfeito'.freeze

  # O que a tela põe no lugar do cartão feito, ou nil. A campanha marcada para depois mostra como ela está na conta; a que saiu
  # segue no cartão dela: para quem e a mensagem.
  # Depois do prazo de desfazer a execução some, e fica o que foi feito.
  def self.para_tela(turno)
    marcada = ::Autonomia::Guide::CartaoDaCampanha::NaConta.do_turno(turno)
    return marcada.para_tela if marcada

    id = turno.diagnostico.to_h[NO_TURNO]
    acao = turno.acao.to_h
    return if id.nil? || campanha_que_saiu?(acao)

    execucao = ::Autonomia::Guide::Execucao.find_by(id: id)
    return execucao.resumo_do_feito if execucao

    { 'passos' => [{ 'acao' => acao['nome'], 'frase' => acao.dig('descricao', 'frase'), 'ok' => true }], 'vencida' => true,
      **o_que_deu_o_desfazer(turno) }
  end

  # A automação que ficou pausada pode ter sido ligada desde então.
  def self.o_que_deu_o_desfazer(turno)
    desfeito = turno.diagnostico[DESFEITO].to_h
    return desfeito if desfeito['relatorio'].blank?

    desfeito.merge('relatorio' => ::Autonomia::Guide::PausadasPeloBloco.atualizar(desfeito['relatorio']))
  end

  # Chamado pelo `Desfazer`, na transação dele.
  def self.desfeito(execucao)
    marca = { DESFEITO => execucao.resumo.slice('passos', 'desfeita_em', 'relatorio', 'pendencias') }
    ::Autonomia::Guide::Turno.de(execucao.account, execucao.user).where('diagnostico ->> ? = ?', NO_TURNO, execucao.id.to_s)
                             .update_all(['diagnostico = diagnostico || ?::jsonb', marca.to_json]) # rubocop:disable Rails/SkipsModelValidations
  end

  def self.campanha_que_saiu?(acao)
    return false unless ::Autonomia::Guide::CartaoDaCampanha::LEITORES.key?(acao['nome'])

    ::Autonomia::Guide::Acoes::SEM_DESFAZER.include?(acao['nome']) || ::Autonomia::Guide::CartaoDaCampanha::HoraMarcada.new(acao).mandou_agora?
  end

  def initialize(account:, user:, turno:)
    @account = account
    @user = user
    @turno = turno
  end

  # -> o `Acoes::Resultado` da ação. Sem saber se foi feita (`incerto`), o passo fica sem desfecho.
  def executar(acoes, acao, dados)
    resultado = nil
    com_volta = acoes.desfazivel?(acao)
    passo = comecar(acao, dados, com_volta)
    concluir = ->(feito) { @execucao.terminar_passo(passo, feito: feito.ok, registro: feito.registro) unless feito.incerto }
    ::Autonomia::Guide::Diario.gravando(@execucao, passo, ao_persistir: concluir, com_volta: com_volta) do
      resultado = acoes.executar(acao, dados)
    end
  rescue ActiveRecord::ActiveRecordError => e
    # A ação rodou, e só a anotação dela falhou: vale o que ela deu, sem Desfazer.
    raise if resultado.nil?

    Rails.logger.error("[autonomia][guide][passo_do_sim] account=#{@account.id} acao=#{acao} #{e.class}: #{e.message}")
    resultado
  end

  # O servidor caiu depois de anotar o passo e antes de anotar o turno, ou o registro criado está no banco.
  def feito?
    return false if execucao.nil?

    ::Autonomia::Guide::RegistroDoPasso.fechar!(execucao)
    execucao.passos.first&.fetch('ok', nil) == true
  end

  # A conferência achou o resultado no dado: a lista do que o Guia fez também o mostra.
  def dar_por_feito = (execucao.terminar_passo(0, feito: true) if execucao&.passos.present? && !feito?)

  # O número do que a ação criou.
  def registro = execucao&.passos&.first&.fetch('registro', nil)

  # Com certeza nada foi feito: a lista não ganha uma linha vazia.
  def esquecer = execucao&.destroy!

  private

  def execucao
    id = @turno&.diagnostico.to_h[NO_TURNO]
    @execucao ||= (::Autonomia::Guide::Execucao.de(@account, @user).find_by(id: id) if id)
  end

  def comecar(acao, dados, com_volta)
    @execucao = ::Autonomia::Guide::Execucao.abrir(account: @account, user: @user)
    @turno&.update!(diagnostico: @turno.diagnostico.to_h.merge(NO_TURNO => @execucao.id))
    @execucao.comecar_passo(acao: acao, frase: @turno&.acao.to_h.dig('descricao', 'frase') || dados[:descricao],
                            alvo: ::Autonomia::Guide::AlvoDoPasso.de(acao, dados), sem_volta: !com_volta)
  end
end
