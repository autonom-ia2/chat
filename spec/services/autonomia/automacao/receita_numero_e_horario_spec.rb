require 'rails_helper'

# #3471: a automação ligada que nunca dispara, sem aviso. O número comparado a um texto (o id do contato escrito como
# nome) é recusado ao salvar e ao ligar; "dentro do horário" numa caixa sem horário de atendimento vira aviso no editor.
RSpec.describe 'Automação: filtro impossível e caixa sem horário' do # rubocop:disable RSpec/DescribeClass
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }

  def receita(filtros: [], passos: [{ 'id' => 'p1', 'tipo' => 'parar' }])
    { 'gatilho' => { 'tipo' => 'mensagem.criada', 'filtros' => filtros }, 'passos' => passos }
  end

  def filtro(campo, operador, valor = nil)
    { 'campo' => { '$valor' => campo }, 'op' => operador, 'valor' => valor }.compact
  end

  def problemas(*filtros)
    Autonomia::Automacao::Receita.new(receita(filtros: filtros), conta: account, account_user: nil).problemas
  end

  describe 'número comparado a texto (Receita::Condicoes)' do
    it 'recusa o id do contato comparado a um nome e aponta a etiqueta' do
      frase = I18n.t('autonomia.automacao.receita.valor_nao_numerico_do_contato', passo: 'gatilho', caminho: 'contato.id', valor: 'campanha-natal')

      expect(problemas(filtro('contato.id', 'igual', 'campanha-natal'))).to include(frase)
    end

    it 'recusa outro número comparado a texto, com a frase geral' do
      expect(problemas(filtro('card.etapa_id', 'igual', 'Novo')))
        .to include(I18n.t('autonomia.automacao.receita.valor_nao_numerico', passo: 'gatilho', caminho: 'card.etapa_id', valor: 'Novo'))
    end

    it 'aceita o número, como número ou como texto de número, e os operadores sem valor', :aggregate_failures do
      numero = ->(campo, valor) { I18n.t('autonomia.automacao.receita.valor_nao_numerico', passo: 'gatilho', caminho: campo, valor: valor) }

      expect(problemas(filtro('card.etapa_id', 'igual', 42))).not_to include(numero.call('card.etapa_id', 42))
      expect(problemas(filtro('conversa.caixa_id', 'igual', '7'))).not_to include(numero.call('conversa.caixa_id', '7'))
      expect(problemas(filtro('contato.empresa_id', 'vazio'))).not_to include(numero.call('contato.empresa_id', nil))
    end

    it 'não mexe no valor de texto de campo que não é número' do
      texto = I18n.t('autonomia.automacao.receita.valor_nao_numerico', passo: 'gatilho', caminho: 'conversa.prioridade', valor: 'urgent')

      expect(problemas(filtro('conversa.prioridade', 'igual', 'urgent'))).not_to include(texto)
    end
  end

  describe Autonomia::Automacao::SemHorarioDeAtendimento do
    let(:no_horario) { filtro('conversa.no_horario', 'igual', false) }
    let!(:sem_horario) { create(:inbox, account: account, working_hours_enabled: false) }
    let!(:com_horario) { create(:inbox, account: account, working_hours_enabled: true) }

    def automacao_com(receita)
      create(:autonomia_automacao, account: account, ligada_por: admin).tap { |item| item.salvar_versao!(receita: receita, autor: admin) }
    end

    it 'diz só as caixas sem horário, quando a receita olha o horário', :aggregate_failures do
      caixas = described_class.caixas(automacao_com(receita(filtros: [no_horario])))

      expect(caixas).to eq([{ id: sem_horario.id, nome: sem_horario.name }])
    end

    it 'olha só a caixa do filtro "a caixa é"' do
      caixa = filtro('conversa.caixa_id', 'igual', com_horario.id)

      expect(described_class.caixas(automacao_com(receita(filtros: [no_horario, caixa])))).to be_empty
    end

    it 'não avisa quando a receita não lê o horário' do
      expect(described_class.caixas(automacao_com(receita))).to be_empty
    end

    it 'entra no editor da tela só quando há o que avisar', :aggregate_failures do
      com_aviso = Autonomia::Automacao::ParaTela.do_editor(automacao_com(receita(filtros: [no_horario])), nil)
      sem_aviso = Autonomia::Automacao::ParaTela.do_editor(automacao_com(receita), nil)

      expect(com_aviso[:sem_horario]).to eq([{ id: sem_horario.id, nome: sem_horario.name }])
      expect(sem_aviso).not_to have_key(:sem_horario)
    end
  end
end
