# A separação entre o Guia e os apps conectados (#4085), medida pelas listas reais: o roteador, os catálogos dos dois e o que as
# ferramentas do app devolvem. O limite é o retrato em spec/fixtures/files/limites_dos_apps.yml.
class LimitesDosApps
  RETRATO = YAML.safe_load(Rails.root.join('spec/fixtures/files/limites_dos_apps.yml').read).freeze

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  # O que o app ganhou do que não alcançava. Tem de vir vazio.
  def ganhou
    { faz: RETRATO['nao_faz'] & catalogo_do_app('write'), le: RETRATO['nao_le'] & catalogo_do_app('read'),
      sem_o_sim: RETRATO['so_com_o_sim'].select { |acao| do_app { |app| app.acoes.desfazivel?(acao) } } }.compact_blank
  end

  # O que só o Guia alcança e ainda não está no retrato: sem a linha, ninguém percebe se um dia o app ganhar.
  def fora_do_retrato
    { faz: guia.catalogo - catalogo_do_app('write') - RETRATO['nao_faz'],
      le: ::Autonomia::Guide::Consulta.new(account: @account, user: @user).catalogo - catalogo_do_app('read') - RETRATO['nao_le'] }.compact_blank
  end

  # Pede ao app, pelas ferramentas dele, cada linha do retrato: a que ele não faz, até com o sim. `pedidos` é o que o spec anota no lugar da
  # chamada à plataforma ([verbo, caminho]). -> as linhas que saíram. Tem de vir vazio.
  def saiu(pedidos)
    escritas = RETRATO['nao_faz'].index_with(true).merge(RETRATO['so_com_o_sim'].index_with(false))
    leituras = RETRATO['nao_le']
    do_app do
      escritas.each { |acao, sim| ::Mcp::Tools::PlatformAction.perform(action: acao, description: 'x', path: ids(acao), confirmed: sim) }
      leituras.each { |recurso| ::Mcp::Tools::PlatformRead.perform(resource: recurso, params: ids(recurso)) }
    end
    (escritas.keys + leituras.map { |recurso| "GET #{recurso}" }).select { |linha| pedidos.include?(pedido_de(linha)) }
  end

  # Linha de rota que mudou de nome ou saiu: ela não protege mais nada.
  def sem_rota = RETRATO.values_at('nao_faz', 'so_com_o_sim').flatten + RETRATO['nao_le'].map { |recurso| "GET #{recurso}" } - rotas

  private

  def ids(linha) = linha.split('/').select { |parte| parte.start_with?(':') }.to_h { |parte| [parte.delete_prefix(':'), '1'] }

  def pedido_de(linha)
    verbo, recurso = linha.split(' ', 2)
    [verbo, ::Autonomia::Guide::Rotas.caminho(@account.id, recurso.split('/').map { |parte| parte.start_with?(':') ? '1' : parte })]
  end

  def guia = ::Autonomia::Guide::Acoes.new(account: @account, user: @user)

  def rotas
    Rails.application.routes.routes.map do |rota|
      "#{rota.verb} #{::Autonomia::Guide::Rotas.recurso(rota.path.spec.to_s.sub('(.:format)', ''))}"
    end
  end

  # Pela ferramenta que o app chama, e não pela classe: ela é que escolhe de quem é o catálogo.
  def catalogo_do_app(tipo) = do_app { ::Mcp::Tools::PlatformCatalog.perform(kind: tipo).structured_content[:entries] }

  def do_app
    antes = Current.user
    Current.user = @user
    ::Mcp::Tools::PlatformAction.send(:on_account, @account.account_users.find_by!(user: @user)) do
      yield ::Mcp::Tools::PlatformAction.send(:contexto)
    end
  ensure
    Current.user = antes
  end
end
