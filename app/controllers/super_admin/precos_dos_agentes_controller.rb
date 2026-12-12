# A página "Preços dos agentes" do super admin (#3719, PR 5a): o preço por mês, os dias grátis e a oferta de cada
# agente cobrado, para quem ainda não começou. A leitura, a validação e a gravação moram em
# `Autonomia::PrecosDosAgentes::Formulario`; aqui só o caminho da página.
#
# Quando o envio tira o preço de algum agente do 0, a página não grava de primeira: mostra quantas contas sem cobrança
# passam a ter o preço novo e os dias grátis a partir de hoje, e só grava no "Salvar e aplicar" daquela prévia.
class SuperAdmin::PrecosDosAgentesController < SuperAdmin::ApplicationController
  # O save já foi gravado quando a limpeza do cache falha (ela roda depois do commit).
  CACHE_FORA = [Redis::BaseError, RedisClient::Error, ConnectionPool::TimeoutError].freeze

  def show
    @formulario = Autonomia::PrecosDosAgentes::Formulario.new
  end

  def update
    @formulario = Autonomia::PrecosDosAgentes::Formulario.new
    return render(:show, status: :unprocessable_entity) unless @formulario.receber(envio)

    @previa = @formulario.previa
    return render(:show) if @previa.any? && params[:previa_de] != @formulario.assinatura

    @formulario.salvar!
    redirect_to super_admin_precos_dos_agentes_path, notice: aviso_de_salvo
  rescue *CACHE_FORA => e
    Rails.logger.warn("[autonomia][precos_dos_agentes] salvo, mas o cache não foi limpo #{e.class}")
    redirect_to super_admin_precos_dos_agentes_path, alert: t('super_admin.precos_dos_agentes.cache_fora')
  end

  private

  # Com a saída do 0, o aviso conta quantas contas saíram do grátis (as liberadas recebem o preço e seguem sem pagar).
  def aviso_de_salvo
    pagantes = @previa.values.sum { |saida| saida[:planos] - saida[:liberados] }
    return t('super_admin.precos_dos_agentes.salvo') if pagantes.zero?

    t('super_admin.precos_dos_agentes.salvo_com_saida', count: pagantes)
  end

  # Só o formato do formulário: `precos` que não seja um hash (PATCH feito à mão) conta como nada enviado.
  def envio
    precos = params[:precos]
    return {} unless precos.is_a?(ActionController::Parameters)

    precos.permit(Autonomia::PlanoDeAgente.agentes.index_with { %i[preco dias oferta] }).to_h
  end
end
