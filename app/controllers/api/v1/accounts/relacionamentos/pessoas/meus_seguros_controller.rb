# O botão "Mandar seguros para Marina" (#4145), na conversa e na ficha: como está o último link, mandar e cancelar. Pede poder
# editar a pessoa, como guardar um seguro dela. `conversa`: o número da que está aberta na tela; o link sai nela se for do
# WhatsApp e se quem toca pode escrever nela.
class Api::V1::Accounts::Relacionamentos::Pessoas::MeusSegurosController < Api::V1::Accounts::Relacionamentos::CarteiraController
  before_action :sem_parametros, only: :destroy
  before_action :achar_pessoa

  # GET pessoas/:id/meus_seguros { conversa }
  def show
    @conversa = params[:conversa].presence&.to_s
    responder
  end

  # POST pessoas/:id/meus_seguros { cpf, conversa } — `abrir`: o endereço do WhatsApp de quem atende, com a mensagem pronta.
  def create
    recebido = corpo(:cpf, :conversa)
    @conversa = recebido['conversa']
    responder(abrir: mandar.call(cpf: recebido['cpf']))
  end

  # DELETE pessoas/:id/meus_seguros
  def destroy
    mandar.cancelar
    responder
  end

  private

  def achar_pessoa
    @pessoa = Current.account.contacts.find(params[:id])
    authorize @pessoa, :update?
  end

  # Um novo a cada vez: a resposta relê o que o toque mudou.
  def mandar = ::Carteira::MeusSeguros::Mandar.new(@pessoa, user: Current.user, conversa: @conversa)

  def responder(**mais)
    response.headers['Cache-Control'] = 'private, no-store'
    render json: mandar.para_a_tela.merge(mais)
  end
end
