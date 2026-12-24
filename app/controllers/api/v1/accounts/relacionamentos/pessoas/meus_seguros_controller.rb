# O botão "Mandar seguros para Marina" (#4145), na conversa e na ficha: como está o último link, mandar e cancelar. Pede poder
# editar a pessoa, como guardar um seguro dela. Uma conversa só é usada se quem toca pode escrever nela.
class Api::V1::Accounts::Relacionamentos::Pessoas::MeusSegurosController < Api::V1::Accounts::Relacionamentos::CarteiraController
  before_action :sem_parametros, except: :create
  before_action :achar_pessoa

  # GET pessoas/:id/meus_seguros
  def show
    responder
  end

  # POST pessoas/:id/meus_seguros { cpf } — `abrir`: o endereço do WhatsApp de quem atende, com a mensagem pronta.
  def create
    responder(abrir: mandar.call(cpf: corpo(:cpf)['cpf']))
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

  def mandar = @mandar ||= ::Carteira::MeusSeguros::Mandar.new(@pessoa, user: Current.user)

  def responder(**mais)
    response.headers['Cache-Control'] = 'private, no-store'
    render json: ::Carteira::MeusSeguros::Mandar.new(@pessoa, user: Current.user).para_a_tela.merge(mais)
  end
end
