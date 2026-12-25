# A campanha que o Guia marcou direto, porque a pessoa pediu (#4082): a mesma situação e o mesmo "Cancelar campanha" da que
# saiu do cartão. Aqui ela fica no passo da execução, porque um pedido pode marcar mais de uma e fazer outras coisas junto.
class Autonomia::Guide::CartaoDaCampanha::DoPasso < Autonomia::Guide::CartaoDaCampanha::NaConta
  # No passo: { tipo, id, publico, nome, cancelada }.
  NO_PASSO = 'campanha'.freeze
  PODE_VER = 'campaign_view'.freeze

  # Só a que ficou para depois e que o Desfazer não alcança.
  def self.anotar(execucao, indice, acao, dados)
    passo = execucao.passos[indice]
    return unless passo['ok'] && passo['sem_volta']

    campanha = criada(execucao.account, acao.to_s, dados.as_json, passo['registro'])
    execucao.anotar_no_passo(indice, NO_PASSO => identidade(campanha).merge('nome' => nome_de(campanha))) if para_depois?(campanha)
  end

  # nil também para quem não vê mais as Campanhas: fica a frase de quando foi feito, sem o que mudou nela depois.
  def self.da_execucao(execucao, indice)
    return unless indice.between?(0, execucao.passos.size - 1) && execucao.passos[indice][NO_PASSO].present?

    new(execucao, indice) if execucao.account.account_users.find_by(user_id: execucao.user_id)&.permission_granted?(PODE_VER)
  end

  # Alguma campanha do pedido ainda vai sair, está saindo ou está parada?
  def self.em_aberto?(execucao)
    execucao.passos.each_index.any? { |indice| execucao.passos[indice][NO_PASSO].present? && new(execucao, indice).em_aberto? }
  end

  def initialize(execucao, indice) # rubocop:disable Lint/MissingSuper
    @execucao = execucao
    @indice = indice
  end

  def em_aberto? = %w[marcada saindo pausada].include?(situacao)

  # O que muda no passo que a tela mostra.
  def para_tela
    { 'frase' => frase, 'campanha' => { 'passo' => @indice, 'nome' => nome, 'situacao' => situacao, 'cancela' => cancela?, 'tela' => tela }.compact }
  end

  private

  def conta = @execucao.account
  def dono = @execucao.user
  def guardada = @execucao.passos[@indice][NO_PASSO]
  def nome_guardado = guardada['nome']

  def anotar_o_cancelamento(como)
    @execucao.with_lock { @execucao.anotar_no_passo(@indice, NO_PASSO => guardada.merge('cancelada' => como)) }
  end
end
