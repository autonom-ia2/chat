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
    return redirect_to(super_admin_precos_dos_agentes_path) if envio.empty?

    @formulario = Autonomia::PrecosDosAgentes::Formulario.new
    return render(:show, status: :unprocessable_entity) unless @formulario.receber(envio)

    @previa = @formulario.previa
    return render(:show) if @previa.any? && params[:previa_de] != @formulario.assinatura

    salvar_e_voltar
  rescue *CACHE_FORA => e
    Rails.logger.warn("[autonomia][precos_dos_agentes] salvo, mas o cache não foi limpo #{e.class}")
    redirect_to super_admin_precos_dos_agentes_path, alert: t('super_admin.precos_dos_agentes.cache_fora')
  end

  private

  # As contas que saem do grátis são contadas antes de salvar: depois, os planos já não estão no 0.
  def salvar_e_voltar
    aviso = aviso_de_salvo(@formulario.contas_que_saem_do_gratis)
    @formulario.salvar!
    redirect_to super_admin_precos_dos_agentes_path, notice: aviso
  end

  # Com a saída do 0, o aviso conta quantas contas saíram do grátis (as liberadas recebem o preço e seguem sem pagar).
  def aviso_de_salvo(contas)
    return t('super_admin.precos_dos_agentes.salvo') if contas.zero?

    t('super_admin.precos_dos_agentes.salvo_com_saida', count: contas)
  end

  # Só o formato do formulário: `precos` que não seja um hash (PATCH feito à mão) conta como nada enviado, e nada grava.
  def envio
    @envio ||= begin
      precos = params[:precos]
      precos.is_a?(ActionController::Parameters) ? precos.permit(Autonomia::PlanoDeAgente.agentes.index_with { %i[preco dias oferta] }).to_h : {}
    end
  end
end
