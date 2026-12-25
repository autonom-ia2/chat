# The Guide's action engine (Autonomia::Guide::Acoes), driven by an app connected over MCP (#3106).
# Same door as the Guide: the user's token through the real endpoint, so Pundit and the account apply as on screen.
# The audit log says it was the app, by name, so the account knows who did it.
class Mcp::Plataforma::Acoes < Autonomia::Guide::Acoes
  AUDITORIA = 'mcp_action'.freeze

  def initialize(app_name:, **)
    @app_name = app_name.to_s
    super(**)
  end

  # #4085: the Guide does for the person everything they can do. The connected apps keep their own limits until Rodrigo decides
  # the MCP: what only the screen does, and asking first for anything the undo journal does not reach.
  def self.lista_so_na_tela = Autonomia::Guide::SoNaTelaDosModulos::ACOES

  def self.textos_da_tela = 'only_on_screen'

  def self.fora_do_catalogo?(acao) = super || Autonomia::Guide::SoNaTelaDosModulos::FORA_DOS_APPS.include?(acao.to_s)

  # Reads keep the limits they had: what is only on screen, and the Reports screen numbers (v2), stay out.
  def self.fora_da_leitura?(recurso)
    fora_do_catalogo?("GET #{recurso}") || recurso.to_s.start_with?("#{Autonomia::Guide::Rotas::V2}/")
  end

  # The Guide's undo brings a deleted label back (#4085). The apps keep asking first, as before.
  STILL_CONFIRM = ['DELETE labels/:id'].freeze

  # Also by what the body does: turning on something that acts by itself, changing a credential.
  def desfazivel?(acao, dados = nil)
    return false if STILL_CONFIRM.include?(acao.to_s)

    super && !Autonomia::Guide::PeloQueFaz.sem_volta?(@account, acao.to_s, dados, dados && conferencia(acao, dados))
  end

  private

  def trilha = { 'app' => @app_name }

  # #3117: o Guia passou a fazer para qualquer pessoa da conta; os apps conectados seguem só para quem administra (salvo as
  # regras automáticas, com a chave delas) até o Rodrigo decidir o MCP.
  def so_administrador? = true
end
