# A SUGESTÃO DE RESPOSTA SÓ CONSULTA (#4165). Quem pede uma sugestão espera um texto: o agente usa o que é leitura e sem
# custo, e a ferramenta que grava fora (a HTTP fora do GET, a nativa que declara `escreve?`) ou cobra (a Premium) não vai ao
# modelo. Vale no agente e em quem ele consulta (`Specialists::Runner`). O atendimento, o Testar e a conversa da
# equipe com o copiloto seguem com todas.
#
# A assíncrona fica: sem conversa para entregar ela já recusa o disparo, e o modelo lê que nada foi aberto.
module Autonomia::Agents::Tools::SoConsulta
  AVISO = 'Esta resposta é uma sugestão que a equipe lê antes de enviar. Aqui você só consulta: as ferramentas que gravam, ' \
          'enviam ou cobram não estão disponíveis. Não diga que marcou, enviou ou registrou algo, nem invente o que elas ' \
          'trariam.'.freeze

  def self.entre(ferramentas, ligada) = ligada ? ferramentas.select(&:so_consulta?) : ferramentas

  # -> a mensagem para o modelo, só quando alguma ferramenta ficou de fora: a sugestão dos outros agentes não muda.
  def self.aviso(ferramentas, ligada)
    return [] if !ligada || ferramentas.all?(&:so_consulta?)

    [::Autonomia::Agents::PromptParts::Mensagem.montar('developer', AVISO)]
  end

  def so_consulta? = async? || !(escreve? || cobra?)

  def cobra? = @record.present? && @record.pronta? && ::Autonomia::FerramentasProntas::Premium.fonte?(@record.fonte_do_catalogo)
end
