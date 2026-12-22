# As perguntas prontas do Direct na tela do canal (#4012, parte "Trazer conversas").
#
# GET    inboxes/:inbox_id/instagram_perguntas            → o estado guardado, sem ir ao Instagram (a tela espera a publicação)
# POST   inboxes/:inbox_id/instagram_perguntas/conferir   → lê o Instagram e devolve o estado com `leitura`: 'ok', 'falhou'
#        ou 'entrar'. Quem só vê o canal também confere: nada muda no Instagram.
# POST   inboxes/:inbox_id/instagram_perguntas/escrever   → a IA escreve. Sem `outras_que_nao`, guarda como a sugestão da
#        caixa, uma vez; com elas, devolve em `escritas` sem guardar: o dono ainda vai conferir.
# PUT    inboxes/:inbox_id/instagram_perguntas            perguntas[] → guarda e põe no Instagram pelo job
# POST   inboxes/:inbox_id/instagram_perguntas/ficar      → fica com as que já estão no Instagram, sem escrever lá
# DELETE inboxes/:inbox_id/instagram_perguntas            vistas[] (depois de uma recusa, as que a pessoa viu que estão lá) →
#        tira do Instagram; elas continuam guardadas aqui. 422 com `error`: 'continuam' (vimos que ainda estão lá),
#        'nao_sabemos' (o Instagram não confirmou), 'entrar' (o login caiu) ou, sem apagar nada, 'nao_vimos' (não deu para
#        ler) e 'mudaram' (as que estão lá são outras)
#
# Ver: quem vê a tela do canal. Mudar: `inbox_manage`. Só com a flag da conta e em caixa do Instagram; fora disso, 404.
class Api::V1::Accounts::Inboxes::InstagramPerguntasController < Api::V1::Accounts::BaseController
  AUDIT_ACTION = 'instagram_ready_questions'.freeze

  before_action :fetch_inbox

  def show
    render json: na_tela
  end

  def conferir
    leitura = perguntas.conferir!
    render json: na_tela.merge(leitura: leitura)
  end

  def escrever
    outras = Array(params.permit(outras_que_nao: [])[:outras_que_nao]).map(&:to_s)
    return render json: { escritas: escritor.call(outras_que_nao: outras) } if outras.any?

    perguntas.sugerir!(escritor)
    render json: na_tela
  end

  def update
    perguntas.publicar!(params.permit(perguntas: [])[:perguntas])
    auditar!('publish')
    render json: na_tela
  end

  def ficar
    return render json: { error: 'nothing_to_keep' }, status: :unprocessable_entity unless perguntas.ficar!

    auditar!('keep')
    render json: na_tela
  end

  def destroy
    resultado = perguntas.retirar!(vistas: params.permit(vistas: [])[:vistas])
    return render json: { error: resultado }, status: :unprocessable_entity unless resultado == 'saiu'

    auditar!('remove')
    render json: na_tela
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, action_name.in?(%w[show conferir]) ? :settings? : :update?
    head :not_found unless @inbox.instagram_direct? && Instagram::Portas::Perguntas.ligada?(Current.account)
  end

  def perguntas
    @perguntas ||= Instagram::Portas::Perguntas.new(@inbox)
  end

  def escritor
    @escritor ||= Instagram::Portas::EscreverPerguntas.new(@inbox)
  end

  def na_tela
    Instagram::Portas::PerguntasNaTela.new(perguntas, escritor).call
  end

  def auditar!(acao)
    Audited.audit_class.create!(
      auditable: Current.account, user: Current.user, action: AUDIT_ACTION,
      audited_changes: { 'inbox_id' => @inbox.id, 'action' => acao, 'questions' => perguntas.porta.perguntas.size }
    )
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
  end
end
