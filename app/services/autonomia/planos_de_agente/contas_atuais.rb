# AS CONTAS DE ANTES DO PLANO (#3719, decisão 4). Grava o plano de quem já usa um agente cobrado, para que nada mude
# quando o plano passar a valer:
# - a conta com a Cotação ligada pelo super admin (`autonomia_insurance_enabled`) ganha o plano do Agente de Cotação
#   liberado sem cobrança;
# - a conta com um contratado liberado pelo super admin (`Contratados::Liberacao`) ganha o plano daquele modelo
#   liberado;
# - a conta com um contratado nos dias grátis ou em pausa ganha o plano com o preço e os dias que a tela mostrava
#   (o padrão do código: R$ 197,00 e 7 dias) e o começo que já tem (o primeiro contratado do modelo, apagados inclusive);
# - a conta com a Prospecção ligada pelo super admin (`autonomia_prospecting_enabled`, #3912 decisão 2) ganha o plano
#   da Prospecção liberado sem cobrança, sem começo (ela não tem agente; `Gratis.comeco_de` conta da criação do plano).
#
# Origem `legado`, sem aceite: esta tarefa nunca grava um aceite (o registro do aceite é do PR 2) e nunca pausa uma
# conta. Liberado e começo saem das mesmas leituras que o `Contratados::Gratis` faz sem plano, então o estado de cada
# conta é o mesmo antes e depois. Idempotente: o plano que já existe fica como está (só o começo vazio é completado,
# como em `PlanosDeAgente.comecar!`). A saída leva só ids e contagens, nunca dado da conta.
class Autonomia::PlanosDeAgente::ContasAtuais
  Candidato = Data.define(:account_id, :agente, :liberado, :gratis_desde)

  # -> os planos que a tarefa grava, um por conta e agente (o liberado vence o grátis da mesma conta e modelo).
  def candidatos
    (cotacao + contratados_liberados + contratados_no_gratis + prospeccao).uniq { |candidato| [candidato.account_id, candidato.agente] }
  end

  # -> { 'novos' => n, 'ja_existiam' => n, 'por_agente' => { agente => n } } dos candidatos, sem gravar nada.
  def previa
    existentes = Autonomia::PlanoDeAgente.pluck(:account_id, :agente).to_set
    lista = candidatos
    novos = lista.reject { |candidato| existentes.include?([candidato.account_id, candidato.agente]) }
    { 'novos' => novos.size, 'ja_existiam' => lista.size - novos.size,
      'por_agente' => novos.group_by(&:agente).transform_values(&:size),
      'liberados' => novos.count(&:liberado) }
  end

  # Grava os planos que faltam. -> { 'gravados' => n, 'ja_existiam' => n }.
  def aplicar!
    contagem = { 'gravados' => 0, 'ja_existiam' => 0 }
    candidatos.each do |candidato|
      plano = gravar(candidato)
      contagem[plano.previously_new_record? ? 'gravados' : 'ja_existiam'] += 1 if plano
    end
    contagem
  end

  private

  # Lê a liberação e grava o plano com a linha da conta travada: o formulário do super admin, que espelha a marca no
  # plano ao salvar a conta, espera a gravação terminar, e o que ele mudou depois da lista vale. -> o plano, ou nil.
  def gravar(candidato)
    account = Account.find_by(id: candidato.account_id)
    return if account.nil?

    account.with_lock do
      liberado = liberado_agora?(account, candidato.agente)
      next if liberado.nil?

      Autonomia::PlanosDeAgente.comecar!(account: account, agente: candidato.agente, origem: 'legado', liberado: liberado,
                                         gratis_desde: candidato.gratis_desde,
                                         preco: Autonomia::PrecosDosAgentes.padrao_de(candidato.agente))
    end
  end

  # A liberação relida na hora de gravar, da conta recém-lida: o super admin pode ter desmarcado depois da lista. ->
  # true/false, ou nil para pular (a Cotação desligada nesse meio-tempo não ganha plano).
  def liberado_agora?(account, agente)
    if agente == Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO
      Autonomia::Insurance::Config.account_enabled?(account) || nil
    elsif agente == Autonomia::PlanoDeAgente::PROSPECCAO
      Autonomia::Prospecting::Config.marca?(account) || nil
    else
      Autonomia::Agents::Contratados::Liberacao.liberado?(account, agente)
    end
  end

  def cotacao
    contas_com(Autonomia::Insurance::Config::INTERNAL_ATTR_KEY).filter_map do |account|
      next unless Autonomia::Insurance::Config.account_enabled?(account)

      Candidato.new(account_id: account.id, agente: Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO, liberado: true,
                    gratis_desde: Autonomia::Agents::Agent.where(account_id: account.id, agent_type: 'insurance_quote')
                                                         .minimum(:created_at))
    end
  end

  def contratados_liberados
    contas_com(Autonomia::Agents::Contratados::Liberacao::CHAVE).flat_map do |account|
      Autonomia::Agents::Contratados::Liberacao.modelos(account).map do |chave|
        Candidato.new(account_id: account.id, agente: chave, liberado: true,
                      gratis_desde: Autonomia::Agents::Contratados::Gratis.inicio(account, chave))
      end
    end
  end

  # Toda conta com um contratado do catálogo, apagado ou não, e o primeiro de cada modelo. A liberada já entrou acima.
  def contratados_no_gratis
    modelo = "config->'#{Autonomia::Agents::Contratados::MARCA}'->>'modelo'"
    Autonomia::Agents::Agent.where("#{modelo} IN (?)", Autonomia::Agents::Contratados::MODELOS.keys)
                            .group(:account_id, Arel.sql(modelo)).minimum(:created_at)
                            .map do |(account_id, chave), comeco|
      Candidato.new(account_id: account_id, agente: chave, liberado: false, gratis_desde: comeco)
    end
  end

  def prospeccao
    contas_com(Autonomia::Prospecting::Config::INTERNAL_ATTR_KEY).filter_map do |account|
      next unless Autonomia::Prospecting::Config.marca?(account)

      Candidato.new(account_id: account.id, agente: Autonomia::PlanoDeAgente::PROSPECCAO, liberado: true, gratis_desde: nil)
    end
  end

  def contas_com(chave)
    Account.where('internal_attributes ? :chave', chave: chave).find_each
  end
end
