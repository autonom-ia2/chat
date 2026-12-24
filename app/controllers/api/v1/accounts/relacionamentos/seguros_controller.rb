# A aba Seguros de Relacionamentos e a gaveta de um seguro (E4, #2897). Leituras: a página, o número de cada grupo, a
# consulta inteira ("Marcar todas"), a frase do topo, as opções de filtro, um seguro e a história dele. Escritas da
# gaveta: corrigir, marcar como cancelado e voltar a ativo; cada uma devolve o seguro como ficou. O PDF fica em
# seguros/pdf_controller.rb. Apagar (E6.5, #2899) é só do seguro de outra corretora (Carteira::DeFora::Apagar): o da
# carteira responde `nao_e_de_fora`; responde 204.
class Api::V1::Accounts::Relacionamentos::SegurosController < Api::V1::Accounts::Relacionamentos::CarteiraController
  DA_LISTA = %i[index todos contagens].freeze
  LEITURAS_DE_UM = %i[show historia].freeze
  ESCRITAS = %i[update cancelar voltar_a_ativo destroy].freeze
  CAMPOS = ::Carteira::Campos::COLUNAS.keys.freeze

  before_action :sem_parametros, except: DA_LISTA + ESCRITAS
  before_action :achar_seguro, only: LEITURAS_DE_UM + ESCRITAS
  before_action :poder_ver, only: LEITURAS_DE_UM
  before_action :poder_editar, only: ESCRITAS

  def index
    seguros = consulta
    render json: { itens: apresentacao.de_cada(seguros.itens), total: seguros.total, temMais: seguros.tem_mais? }
  end

  # Para "Marcar todas as N": sem página e sem teto.
  def todos
    itens = consulta.todos
    render json: { itens: itens, total: itens.size }
  end

  def contagens
    render json: consulta.contagens
  end

  def resumo
    render json: ::Carteira::Resumo.new(Current.account, quem: pundit_user).call
  end

  def opcoes_de_filtro
    render json: ::Carteira::OpcoesDeFiltro.new(Current.account, quem: pundit_user).call
  end

  def show
    ::Carteira::Coberturas.pedir_o_pagamento(@seguro)
    responder_seguro
  end

  def historia
    render json: ::Carteira::Historia.new(@seguro, quem: pundit_user).call
  end

  def update
    responder_seguro(::Carteira::Corrigir.new(@seguro, corpo(*CAMPOS), user: Current.user).call)
  end

  def destroy
    corpo
    ::Carteira::DeFora::Apagar.new(@seguro, user: Current.user).call
    head :no_content
  end

  def cancelar
    corpo
    responder_seguro(cancelamento.cancelar)
  end

  def voltar_a_ativo
    corpo
    responder_seguro(cancelamento.voltar_a_ativo)
  end

  private

  def cancelamento
    ::Carteira::Cancelamento.new(@seguro, user: Current.user)
  end

  def consulta
    pedido = conferido(params.permit(:grupo, :busca, :ordem, :pagina, filtros: [:tipo, :seguradora, :cuida]))
    ::Carteira::Consulta.new(Current.account, pedido, quem: pundit_user)
  end
end
