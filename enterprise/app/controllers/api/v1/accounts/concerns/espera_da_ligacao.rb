# Espera com música e passar a ligação da caixa WAHA para um colega (#3512), no WahaCallsController. Contrato:
# comentário da #3512, seções 7 e 9. Só com o motor que anuncia "hold" (`callsFeatures`); sem ele, 422.
# - hold / resume: só quem está com a ligação. Resume com passagem em andamento é "Voltar para o cliente".
# - colegas: quem pode receber (livres, o sugerido da Atribuição primeiro) e quem está ocupado.
# - passagem {user_id, modo}: o cliente vai para a música e o cartão toca só para o colega. 409 `colega_ocupado` quando
#   ele deixou de estar livre.
# - passagem/aceitar (colega). 409 `passagem_mudou` quando a passagem já não está onde o cartão pensa: o aviso pelo
#   ActionCable diz o que aconteceu.
# - passagem/conectou|recusar (colega), passagem/cancelar|concluir (quem passou): 202, feitos num job (#3599), porque falam
#   com o motor por mais tempo do que um pedido de tela pode esperar. O cartão segue o aviso pelo ActionCable. 409
#   `passagem_mudou` quando não há passagem.
# Hold e resume esperam o motor só o limite da tela (Waha::Ligacoes::Espera::TELA): sem resposta, 422 e o cartão diz que
# o cliente ainda ouve a pessoa, com o botão para tentar de novo.
module Api::V1::Accounts::Concerns::EsperaDaLigacao
  extend ActiveSupport::Concern

  ESPERA_E_PASSAGEM = %i[hold resume colegas passagem aceitar_passagem recusar_passagem cancelar_passagem
                         passagem_conectou concluir_passagem].freeze

  included do
    rescue_from Waha::Ligacoes::Passagem::ColegaOcupado, with: :render_colega_ocupado
    rescue_from Waha::Ligacoes::Passagem::Mudou, with: :render_passagem_mudou
  end

  def hold
    espera.segurar
    render json: Waha::Ligacoes::Dados.de(@call.reload)
  end

  def resume
    espera.retomar
    render json: Waha::Ligacoes::Dados.de(@call.reload)
  end

  def colegas
    render json: Waha::Ligacoes::Colegas.new(call: @call, agent: Current.user).lista
  end

  def passagem
    modo = params[:modo].to_s.presence || 'direto'
    return render json: { error: 'modo' }, status: :unprocessable_entity unless Waha::Ligacoes::Passagem::MODOS.include?(modo)

    # Fora da caixa ou escondido pelo funil: 404, como quem não existe (Passagem#abrir! confere com a lista de colegas).
    passagem_da_ligacao.iniciar(Current.account.users.find(params.require(:user_id)), modo)
    head :ok
  end

  def aceitar_passagem
    render json: { audio_url: passagem_da_ligacao.aceitar, call: Waha::Ligacoes::Dados.de(@call.reload) }
  end

  def passagem_conectou
    pedir_na_passagem('conectou')
  end

  def recusar_passagem
    pedir_na_passagem('recusar')
  end

  def cancelar_passagem
    pedir_na_passagem('cancelar')
  end

  def concluir_passagem
    pedir_na_passagem('concluir')
  end

  private

  def espera
    @espera ||= Waha::Ligacoes::Espera.new(call: @call, agent: Current.user)
  end

  def pedir_na_passagem(acao)
    return render_passagem_mudou unless Waha::Ligacoes::PedidoDaPassagemJob.pedir(@call, Current.user, acao)

    head :accepted
  end

  def passagem_da_ligacao
    @passagem_da_ligacao ||= Waha::Ligacoes::Passagem.new(call: @call, agent: Current.user)
  end

  def render_colega_ocupado
    render json: { error: 'colega_ocupado' }, status: :conflict
  end

  def render_passagem_mudou
    render json: { error: 'passagem_mudou' }, status: :conflict
  end
end
