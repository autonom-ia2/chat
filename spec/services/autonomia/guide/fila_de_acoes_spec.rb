require 'rails_helper'

# Várias ações sem desfazer no mesmo pedido (#4085): a pessoa responde uma de cada vez, e nenhuma se perde.
RSpec.describe Autonomia::Guide::FilaDeAcoes do
  let(:conta) { create(:account) }
  let(:pessoa) { create(:user, account: conta, role: :administrator) }
  let(:registro) { Autonomia::Guide::Registro.new }
  let(:contexto) { Autonomia::Guide::Contexto.new(account: conta, user: pessoa, registro: registro) }
  let(:conversa) { Autonomia::Guide::Conversa.create!(account: conta, user: pessoa, titulo: 'apaga as três') }

  def propor(nome, id: nil, corpo: {}, frase: "#{nome} #{id}")
    contexto.propor(nome: nome, dados: { caminho: id ? { id: id } : {}, corpo: corpo }, descricao: { frase: frase })
  end

  def na_ida(numero) = allow(registro).to receive(:ida_atual).and_return(numero)

  def frases(acao = contexto.proposta)
    [acao, *acao.dig(:fila, :proximas)].map { |proposta| proposta.dig(:descricao, :frase) }
  end

  # O turno respondido com as propostas de `contexto`, como o `ChatJob` grava.
  def responder(diagnostico: {})
    turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'apaga', tela: 'home')
    Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Confira.', available: true, acao: contexto.proposta }, diagnostico)
    turno.reload
  end

  def recusar(turno, quem: pessoa)
    Autonomia::Guide::AcaoConfirmada.new(account: conta, user: quem, account_user: nil, pedido: { pedido_id: turno.pedido_id }).recusar
  end

  def na_tela = Autonomia::Guide::Conversa.find(conversa.id).para_tela['turnos']
  def cartoes = na_tela.pluck('acao').pluck('descricao').pluck('frase')
  def turno_de(frase) = conversa.turnos.reload.find { |turno| turno.acao&.dig('descricao', 'frase') == frase }

  describe 'o que entra na fila' do
    it 'com uma só, a proposta sai como sempre saiu' do
      propor('DELETE inboxes/:id', id: 1)

      expect(contexto.proposta.keys).to eq(%i[nome dados descricao])
    end

    it 'sem proposta, não há cartão' do
      expect(contexto.proposta).to be_nil
    end

    it 'guarda todas, na ordem, cada próxima com o próprio pedido', :aggregate_failures do
      3.times { |n| propor('DELETE inboxes/:id', id: n + 1) }

      acao = contexto.proposta
      expect(frases(acao)).to eq(['DELETE inboxes/:id 1', 'DELETE inboxes/:id 2', 'DELETE inboxes/:id 3'])
      expect(acao[:fila]).to include(posicao: 1, total: 3)
      expect(acao[:fila][:proximas].pluck(:fila)).to eq([{ posicao: 2, total: 3 }, { posicao: 3, total: 3 }])
      expect(acao[:fila][:proximas].pluck(:pedido_id).uniq.size).to eq(2)
    end

    it 'duas mensagens para o mesmo cliente na mesma ida são duas', :aggregate_failures do
      na_ida(1)
      propor('POST conversations/:id/messages', id: 7, corpo: { content: 'Oi' }, frase: 'Oi')
      lugar = propor('POST conversations/:id/messages', id: 7, corpo: { content: 'Tudo bem?' }, frase: 'Tudo bem?')

      expect(lugar).to eq(total: 2, no_lugar_de: nil)
      expect(frases).to eq(['Oi', 'Tudo bem?'])
    end

    it 'a correção numa ida seguinte toma o lugar da anterior, sem mudar a ordem', :aggregate_failures do
      na_ida(1)
      propor('PATCH automation_rules/:id', id: 4, corpo: { active: true }, frase: 'Ligar a regra')
      propor('DELETE inboxes/:id', id: 1, frase: 'Apagar a caixa')
      na_ida(2)
      lugar = propor('PATCH automation_rules/:id', id: '4', corpo: { active: true, name: 'Nova' }, frase: 'Ligar a regra Nova')

      expect(lugar).to eq(total: 2, no_lugar_de: 'Ligar a regra')
      expect(frases).to eq(['Ligar a regra Nova', 'Apagar a caixa'])
    end

    it 'duas campanhas, uma em cada ida, são duas', :aggregate_failures do
      na_ida(1)
      propor('POST campaigns', corpo: { title: 'Natal' }, frase: 'Natal')
      na_ida(2)

      expect(propor('POST campaigns', corpo: { title: 'Páscoa' }, frase: 'Páscoa')).to eq(total: 2, no_lugar_de: nil)
      expect(frases).to eq(%w[Natal Páscoa])
    end

    describe 'com a campanha a que falta algo' do
      def campanha(titulo, conserto: nil)
        contexto.propor(nome: 'POST campaigns', dados: { caminho: {}, corpo: { 'title' => titulo, 'audience' => ([] if conserto) } },
                        descricao: { frase: [titulo, ('sem público' if conserto)].compact.join(' '), conserto: conserto }.compact)
      end

      let(:conserto) { { falta: 'Falta escolher quem vai receber.', rotulo: 'Dizer quem recebe', pedido: 'Quais?' } }

      it 'ela fica por último: o botão dela volta para a conversa' do
        campanha('Natal', conserto: conserto)
        propor('DELETE inboxes/:id', id: 1, frase: 'Apagar a caixa')

        expect(frases).to eq(['Apagar a caixa', 'Natal sem público'])
      end

      it 'a mesma, completada numa ida seguinte, toma o lugar dela', :aggregate_failures do
        na_ida(1)
        campanha('Natal', conserto: conserto)
        na_ida(2)

        expect(campanha('Natal')).to eq(total: 1, no_lugar_de: 'Natal sem público')
        expect(frases).to eq(['Natal'])
      end

      it 'reconhece a mesma também com os campos dentro de `campaign`' do
        na_ida(1)
        campanha('Natal', conserto: conserto)
        na_ida(2)
        contexto.propor(nome: 'POST campaigns', dados: { caminho: {}, corpo: { 'campaign' => { 'title' => 'Natal' } } },
                        descricao: { frase: 'Natal' })

        expect(frases).to eq(['Natal'])
      end

      it 'reconhece o mesmo e-mail pelo registro, mesmo com outra hora' do
        agendar = lambda do |hora, falta|
          contexto.propor(nome: 'POST email_campaigns/campaigns/:id/schedule', dados: { caminho: { id: 7 }, corpo: { 'scheduled_at' => hora } },
                          descricao: { frase: hora, conserto: falta }.compact)
        end
        na_ida(1)
        agendar.call('10h', conserto)
        na_ida(2)
        agendar.call('11h', nil)

        expect(frases).to eq(['11h'])
      end

      it 'a segunda incompleta não entra escondida: o Guia diz que ela vem depois', :aggregate_failures do
        campanha('Natal', conserto: conserto)

        expect(campanha('Páscoa', conserto: conserto)).to eq(depois_de: 'Natal sem público')
        expect(frases).to eq(['Natal sem público'])
      end

      it 'outra campanha não apaga a que faltava completar', :aggregate_failures do
        na_ida(1)
        campanha('Natal', conserto: conserto)
        na_ida(2)

        expect(campanha('Páscoa')).to eq(total: 2, no_lugar_de: nil, falta_em_outra: true)
        expect(frases).to eq(['Páscoa', 'Natal sem público'])
      end
    end

    it 'a mesma proposta repetida é uma só' do
      na_ida(1)
      2.times { propor('DELETE inboxes/:id', id: 1) }

      expect(contexto.proposta).not_to have_key(:fila)
    end

    it 'repetir a segunda numa ida seguinte não apaga a primeira', :aggregate_failures do
      na_ida(1)
      %w[Natal Páscoa].each { |titulo| propor('POST campaigns', corpo: { title: titulo }, frase: titulo) }
      na_ida(2)

      expect(propor('POST campaigns', corpo: { title: 'Páscoa' }, frase: 'Páscoa')).to eq(total: 2, no_lugar_de: nil)
      expect(frases).to eq(%w[Natal Páscoa])
    end
  end

  describe 'a conversa guardada' do
    before { %w[A B C].each_with_index { |frase, n| propor('DELETE inboxes/:id', id: n + 1, frase: frase) } }

    it 'mostra uma por vez, e o resto vai junto dela', :aggregate_failures do
      turno = responder

      expect(cartoes).to eq(['A'])
      expect(na_tela.first.dig('acao', 'fila')).to include('posicao' => 1, 'total' => 3)
      expect(na_tela.first.dig('acao', 'fila', 'proximas').map { |proxima| proxima.dig('descricao', 'frase') }).to eq(%w[B C])
      expect(turno.acao['fila']).to eq('posicao' => 1, 'total' => 3)
    end

    it 'quem recarrega volta para a próxima que falta', :aggregate_failures do
      turno = responder
      turno.update!(acao_estado: 'feita', acao_resultado: 'Pronto.')
      expect(cartoes).to eq(%w[A B])

      recusar(turno_de('B'))
      expect(cartoes).to eq(%w[A B C])
      expect(na_tela.pluck('acao_estado')).to eq(['feita', 'cancelada', nil])
    end

    it 'a que começou e não tem desfecho segura a fila, com as próximas junto', :aggregate_failures do
      responder.update!(acao_estado: 'comecou')

      expect(cartoes).to eq(['A'])
      expect(na_tela.first.dig('acao', 'fila', 'proximas').size).to eq(2)
    end

    it 'com duas sem desfecho, a próxima vai junto de uma só', :aggregate_failures do
      responder
      %w[A B].each { |frase| turno_de(frase).update!(acao_estado: 'comecou') }

      expect(cartoes).to eq(%w[A B])
      expect(na_tela.map { |turno| Array(turno.dig('acao', 'fila', 'proximas')).size }).to eq([0, 1])
    end

    it 'fica antes do que a pessoa escreveu enquanto o Guia trabalhava' do
      turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'apaga', tela: 'home')
      Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'e os funis?', tela: 'home')
      Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Confira.', available: true, acao: contexto.proposta }, {})

      expect(conversa.turnos.reload.map { |t| t.acao&.dig('descricao', 'frase') || t.pergunta }).to eq(['A', 'B', 'C', 'e os funis?'])
    end

    it 'as próximas não são pergunta nem resposta no histórico' do
      responder

      expect(conversa.historico).to eq([{ role: 'user', content: 'apaga' }, { role: 'assistant', content: 'Confira.' }])
    end

    context 'when a pessoa é agente' do
      let(:pessoa) { create(:user, account: conta, role: :agent) }

      it 'somem com a pergunta quando ela perde o acesso' do
        caixa = create(:inbox, account: conta)
        membro = create(:inbox_member, inbox: caixa, user: pessoa)
        responder(diagnostico: { 'acesso' => Autonomia::Guide::AcessoDoTurno.de(conta, pessoa).marca })
        conversa.turnos.reload.first.update!(acao_estado: 'feita')
        expect(cartoes).to eq(%w[A B])

        membro.destroy!

        expect(na_tela).to be_empty
      end
    end
  end

  # #4212: a hora passou, e a pessoa respondeu escrevendo em vez de tocar em "Escolher outra hora".
  describe 'a ação corrigida em outra pergunta' do
    let(:contexto_de_agora) { Autonomia::Guide::Contexto.new(account: conta, user: pessoa, registro: registro) }
    let!(:antiga) do
      campanha(contexto, 'Natal', frase: 'Natal às 10h')
      propor('DELETE inboxes/:id', id: 1, frase: 'Apagar a caixa')
      responder
    end

    def campanha(quem, titulo, frase: titulo, conserto: nil)
      quem.propor(nome: 'POST campaigns', dados: { caminho: {}, corpo: { 'title' => titulo } },
                  descricao: { frase: frase, conserto: conserto }.compact)
    end

    def responder_de_novo
      turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'amanhã às 15h', tela: 'home')
      acao = Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Confira.', available: true, acao: contexto_de_agora.proposta }, {})
      [turno.reload, acao]
    end

    # O que `AcaoConfirmada` grava quando a pessoa toca depois da hora.
    def passar_a_hora(turno)
      conserto = { 'falta' => 'A hora marcada já passou.', 'pedido' => 'Quero outra hora.', 'agora' => true }
      turno.update!(acao: turno.acao.deep_merge('descricao' => { 'conserto' => conserto }))
    end

    it 'toma o lugar da antiga e leva a que esperava, na hora e ao reabrir', :aggregate_failures do
      passar_a_hora(antiga)
      campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
      nova, acao = responder_de_novo

      expect(acao['no_lugar_de']).to eq([antiga.pedido_id])
      expect(frases(acao)).to eq(['Natal às 15h', 'Apagar a caixa'])
      expect(acao['fila']).to include('posicao' => 1, 'total' => 2)
      expect(antiga.reload.acao_estado).to eq('cancelada')
      expect(cartoes).to eq(['Natal às 10h', 'Natal às 15h'])
      expect(na_tela.last['acao']['no_lugar_de']).to eq([antiga.pedido_id])
      expect(na_tela.last.dig('acao', 'fila', 'proximas').pluck('pedido_id')).to eq([turno_de('Apagar a caixa').pedido_id])

      nova.update!(acao_estado: 'feita')
      expect(cartoes).to eq(['Natal às 10h', 'Natal às 15h', 'Apagar a caixa'])
    end

    it 'a que esperava e voltou junto aparece uma vez só', :aggregate_failures do
      passar_a_hora(antiga)
      campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
      contexto_de_agora.propor(nome: 'DELETE inboxes/:id', dados: { caminho: { id: 1 }, corpo: {} }, descricao: { frase: 'Apagar a caixa' })
      nova, acao = responder_de_novo

      expect(frases(acao)).to eq(['Natal às 15h', 'Apagar a caixa'])
      nova.update!(acao_estado: 'feita')
      expect(cartoes).to eq(['Natal às 10h', 'Natal às 15h', 'Apagar a caixa'])
    end

    # Quem responde ao que falta escreve, e o cartão dela perde os botões: na frente, seguraria as outras.
    it 'a corrigida que ainda pede algo fica por último', :aggregate_failures do
      passar_a_hora(antiga)
      campanha(contexto_de_agora, 'Natal', frase: 'Natal sem público', conserto: { falta: 'Falta o público.', pedido: 'Quais?' })
      nova, acao = responder_de_novo

      expect(frases(acao)).to eq(['Apagar a caixa', 'Natal sem público'])
      expect(cartoes).to eq(['Natal às 10h', 'Apagar a caixa'])
      expect(nova.acao.keys).not_to include('pedido_id')

      nova.update!(acao_estado: 'feita')
      expect(cartoes).to eq(['Natal às 10h', 'Apagar a caixa', 'Natal sem público'])
    end

    it 'outra campanha não mexe na que ainda espera a hora', :aggregate_failures do
      passar_a_hora(antiga)
      campanha(contexto_de_agora, 'Páscoa')
      _nova, acao = responder_de_novo

      expect(acao).not_to have_key('no_lugar_de')
      expect(antiga.reload.acao_estado).to be_nil
      expect(na_tela.first.dig('acao', 'fila', 'proximas').size).to eq(1)
    end

    it 'a que já começou não é trocada', :aggregate_failures do
      passar_a_hora(antiga)
      antiga.update!(acao_estado: 'comecou')
      campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
      _nova, acao = responder_de_novo

      expect(acao).not_to have_key('no_lugar_de')
      expect(antiga.reload.acao_estado).to eq('comecou')
    end

    # A prova com duas conexões ao mesmo tempo está no PR; aqui fica cada ordem, uma depois da outra.
    describe 'com o toque na antiga' do
      let(:saidas) { [] }

      before do
        plataforma = instance_double(Autonomia::Guide::Acoes)
        allow(plataforma).to receive(:executar) do |_acao, dados|
          saidas << (dados[:corpo][:title] || dados[:caminho][:id])
          Autonomia::Guide::Acoes::Resultado.new(ok: true, mensagem: 'Pronto.')
        end
        allow(Autonomia::Guide::Acoes).to receive(:new).and_return(plataforma)
      end

      def tocar(turno)
        pedido = { acao: turno.acao['nome'], dados: turno.acao['dados'].deep_symbolize_keys, pedido_id: turno.pedido_id, agora: true }
        Autonomia::Guide::AcaoConfirmada.new(account: conta, user: pessoa, account_user: nil, pedido: pedido).perform
      end

      it 'depois da troca, nada sai, e a tela é levada ao cartão novo', :aggregate_failures do
        passar_a_hora(antiga)
        campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
        nova, = responder_de_novo

        expect(tocar(antiga).estado).to eq('corrigida')
        expect(saidas).to be_empty
        expect(tocar(nova).estado).to eq('feita')
        expect(saidas).to eq(['Natal'])
      end

      it 'antes da troca, a corrigida chega parada', :aggregate_failures do
        passar_a_hora(antiga)
        campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
        turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'às 15h', tela: 'home')
        travel(1.second) { tocar(antiga) }
        acao = Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Confira.', available: true, acao: contexto_de_agora.proposta }, {})

        expect(acao).to include('ja_foi' => true)
        # "Mudei para as 15h" deixaria a pessoa achando que falta tocar.
        expect(turno.reload.resposta).to eq(I18n.t('autonomia.guide.ja_foi'))
        expect(acao).not_to have_key('no_lugar_de')
        expect(saidas).to eq(['Natal'])
      end

      it 'a parada cuja hora passou no toque volta a perguntar, com os botões, ao reabrir', :aggregate_failures do
        passar_a_hora(antiga)
        contexto_de_agora.propor(nome: 'POST campaigns', dados: { caminho: {}, corpo: { 'title' => 'Natal' } },
                                 descricao: { frase: 'Natal às 15h', marcada: { ate: 1.hour.from_now.iso8601, pedido: 'Outra hora.' } })
        turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'às 15h', tela: 'home')
        travel(1.second) { tocar(antiga) }
        Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Confira.', available: true, acao: contexto_de_agora.proposta }, {})
        nova = turno.reload
        expect(nova.acao).to include('ja_foi' => true)
        pedido = { acao: nova.acao['nome'], dados: nova.acao['dados'].deep_symbolize_keys, pedido_id: nova.pedido_id }

        travel(2.hours) do
          desfecho = Autonomia::Guide::AcaoConfirmada.new(account: conta, user: pessoa, account_user: nil, pedido: pedido).perform
          expect(desfecho.estado).to eq('hora_passou')
        end

        expect(saidas).to eq(['Natal'])
        expect(nova.reload.acao).not_to have_key('ja_foi')
        expect(nova.acao.dig('descricao', 'conserto', 'agora')).to be(true)
      end

      # Com outra atrás, tocar em "Escolher outra hora" guarda o "Não" da antiga, e a próxima aparece.
      it 'na que a tela já recusou para mostrar a próxima, também não sai nada', :aggregate_failures do
        passar_a_hora(antiga)
        recusar(antiga)
        campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
        contexto_de_agora.propor(nome: 'DELETE inboxes/:id', dados: { caminho: { id: 1 }, corpo: {} }, descricao: { frase: 'Tirar a caixa' })
        _nova, acao = responder_de_novo

        expect(tocar(antiga).estado).to eq('corrigida')
        expect(saidas).to be_empty
        # A próxima, que voltou igual, sai do cartão de cima e fica na fila deste.
        expect(frases(acao)).to eq(['Natal às 15h', 'Tirar a caixa'])
        expect(turno_de('Apagar a caixa')).to be_corrigida
        expect(cartoes).to eq(['Natal às 10h', 'Apagar a caixa', 'Natal às 15h'])
      end

      it 'antes da troca, com outra para responder: a fala leva a ela, sem dizer que mudou', :aggregate_failures do
        passar_a_hora(antiga)
        campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
        campanha(contexto_de_agora, 'Páscoa', frase: 'Páscoa')
        turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'às 15h', tela: 'home')
        travel(1.second) { tocar(antiga) }
        acao = Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Mudei.', available: true, acao: contexto_de_agora.proposta }, {})

        expect(frases(acao)).to eq(['Páscoa', 'Natal às 15h'])
        expect(turno.reload.resposta).to eq(I18n.t('autonomia.guide.ja_foi_e_segue'))
      end

      it 'duas de mesmo nome, e a primeira já foi: a segunda, que voltou igual, continua perguntando num cartão só', :aggregate_failures do
        segunda = turno_de('Apagar a caixa')
        corpo = { 'title' => 'Natal', 'audience' => [{ 'type' => 'Label', 'id' => 1 }] }
        segunda.update!(acao: segunda.acao.merge('nome' => 'POST campaigns', 'dados' => { 'caminho' => {}, 'corpo' => corpo }))
        passar_a_hora(antiga)
        campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
        contexto_de_agora.propor(nome: 'POST campaigns', dados: { caminho: {}, corpo: corpo }, descricao: { frase: 'Outra Natal' })
        turno = Autonomia::Guide::Turno.abrir(conversa: conversa, pedido_id: SecureRandom.uuid, pergunta: 'às 15h', tela: 'home')
        travel(1.second) { tocar(antiga) }
        acao = Autonomia::Guide::Turno.concluir(turno.pedido_id, { text: 'Mudei.', available: true, acao: contexto_de_agora.proposta }, {})

        expect(frases(acao)).to eq(['Outra Natal', 'Natal às 15h'])
        expect(acao).not_to have_key('ja_foi')
        expect(segunda.reload).to be_corrigida
      end

      it 'a próxima que voltou sozinha e igual fica só no cartão de baixo', :aggregate_failures do
        passar_a_hora(antiga)
        recusar(antiga)
        contexto_de_agora.propor(nome: 'DELETE inboxes/:id', dados: { caminho: { id: 1 }, corpo: {} }, descricao: { frase: 'Tirar a caixa' })
        proxima = turno_de('Apagar a caixa')
        nova, acao = responder_de_novo

        expect(acao).to include('no_lugar_de' => [proxima.pedido_id], 'descricao' => { 'frase' => 'Tirar a caixa' })
        expect(antiga.reload).not_to be_corrigida
        expect([tocar(proxima).estado, tocar(nova).estado]).to eq(%w[corrigida feita])
        expect(saidas).to eq([1])
      end

      it 'a que passou para o turno da pergunta sai uma vez, venha o toque de que aba vier', :aggregate_failures do
        passar_a_hora(antiga)
        esperava = turno_de('Apagar a caixa')
        campanha(contexto_de_agora, 'Natal', frase: 'Natal sem público', conserto: { falta: 'Falta o público.', pedido: 'Quais?' })
        nova, = responder_de_novo
        2.times { tocar(esperava) }

        expect(saidas).to eq([1])
        expect(nova.reload.acao_estado).to eq('feita')
      end

      it 'o "Não" de uma aba antiga vale para o turno em que ela está', :aggregate_failures do
        passar_a_hora(antiga)
        esperava = turno_de('Apagar a caixa')
        campanha(contexto_de_agora, 'Natal', frase: 'Natal sem público', conserto: { falta: 'Falta o público.', pedido: 'Quais?' })
        nova, = responder_de_novo
        recusar(esperava)

        expect(nova.reload.acao_estado).to eq('cancelada')
      end
    end

    it 'a que esperava e voltou com outra frase do modelo é uma só' do
      passar_a_hora(antiga)
      campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
      contexto_de_agora.propor(nome: 'DELETE inboxes/:id', dados: { descricao: 'Tirar a caixa.', caminho: { id: '1' }, corpo: {} },
                               descricao: { frase: 'Tirar a caixa' })
      _nova, acao = responder_de_novo

      expect(frases(acao)).to eq(['Natal às 15h', 'Tirar a caixa'])
    end

    it 'a que esperava com o mesmo nome, em outra caixa, continua na fila', :aggregate_failures do
      passar_a_hora(antiga)
      outra = { 'nome' => 'POST campaigns', 'dados' => { 'caminho' => {}, 'corpo' => { 'title' => 'Natal', 'inbox_id' => 9 } },
                'descricao' => { 'frase' => 'Natal da outra caixa', 'conserto' => { 'falta' => 'Falta o público.' } } }
      esperava = turno_de('Apagar a caixa')
      esperava.update!(acao: esperava.acao.merge(outra))
      campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
      _nova, acao = responder_de_novo

      expect(frases(acao)).to eq(['Natal às 15h', 'Natal da outra caixa'])
      expect(esperava.reload).not_to be_trocada
    end

    it 'a que esperava com o mesmo nome e a mesma caixa também continua: só uma proposta voltou', :aggregate_failures do
      passar_a_hora(antiga)
      outra = { 'nome' => 'POST campaigns', 'dados' => { 'caminho' => {}, 'corpo' => { 'title' => 'Natal', 'message' => 'Outra' } },
                'descricao' => { 'frase' => 'Natal para outro público', 'conserto' => { 'falta' => 'Falta o público.' } } }
      esperava = turno_de('Apagar a caixa')
      esperava.update!(acao: esperava.acao.merge(outra))
      campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
      _nova, acao = responder_de_novo

      expect(frases(acao)).to eq(['Natal às 15h', 'Natal para outro público'])
      expect(esperava.reload.acao_estado).to be_nil
    end

    describe 'com duas de mesmo nome, uma em cada caixa, e as duas pedindo algo' do
      let(:falta) { { 'falta' => 'Falta o público.', 'pedido' => 'Quais?' } }
      let(:esperava) { turno_de('Apagar a caixa') }

      before do
        { antiga => 8, esperava => 9 }.each do |turno, caixa|
          dela = { 'nome' => 'POST campaigns', 'dados' => { 'caminho' => {}, 'corpo' => { 'title' => 'Natal', 'inbox_id' => caixa } },
                   'descricao' => { 'frase' => "Natal da #{caixa}", 'conserto' => falta } }
          turno.update!(acao: turno.acao.merge(dela))
        end
      end

      def completa(caixa)
        corpo = { 'title' => 'Natal', 'inbox_id' => caixa, 'audience' => [{ 'type' => 'Label', 'id' => 1 }] }
        contexto_de_agora.propor(nome: 'POST campaigns', dados: { caminho: {}, corpo: corpo },
                                 descricao: { frase: "Natal da #{caixa}, completa" })
      end

      it 'as duas completas são um cartão para cada campanha', :aggregate_failures do
        [9, 8].each { |caixa| completa(caixa) }
        _nova, acao = responder_de_novo

        expect(frases(acao)).to eq(['Natal da 9, completa', 'Natal da 8, completa'])
        expect(acao['no_lugar_de']).to contain_exactly(antiga.pedido_id, esperava.pedido_id)
        expect(esperava.reload).to be_trocada
      end

      it 'só a que esperava voltou: a que está à vista continua, e a outra é um cartão só', :aggregate_failures do
        completa(9)
        _nova, acao = responder_de_novo

        expect(acao['no_lugar_de']).to eq([esperava.pedido_id])
        expect(antiga.reload.acao_estado).to be_nil
        expect(esperava.reload).to be_trocada
        expect(cartoes).to eq(['Natal da 8', 'Natal da 9, completa'])
      end
    end

    it 'duas esperando com o mesmo nome e a mesma caixa, e uma voltou completa: a outra continua', :aggregate_failures do
      falta = { 'nome' => 'POST campaigns', 'dados' => { 'caminho' => {}, 'corpo' => { 'title' => 'Natal', 'inbox_id' => 9 } },
                'descricao' => { 'frase' => 'Natal da 9', 'conserto' => { 'falta' => 'Falta o público.' } } }
      uma = turno_de('Apagar a caixa')
      uma.update!(acao: uma.acao.merge(falta))
      outra = conversa.turnos.create!(uma.attributes.slice('account_id', 'user_id', 'status', 'resposta', 'diagnostico', 'acao')
                                         .merge('pedido_id' => SecureRandom.uuid, 'created_at' => uma.created_at + Rational(1, 1_000_000)))
      corpo = { 'title' => 'Natal', 'inbox_id' => 9, 'audience' => [{ 'type' => 'Label', 'id' => 1 }] }
      contexto_de_agora.propor(nome: 'POST campaigns', dados: { caminho: {}, corpo: corpo }, descricao: { frase: 'Natal da 9, completa' })
      responder_de_novo

      expect(uma.reload).to be_trocada
      expect(outra.reload.acao_estado).to be_nil
    end

    it 'sem outra atrás, a antiga também dá lugar', :aggregate_failures do
      turno_de('Apagar a caixa').update!(acao_estado: 'cancelada')
      passar_a_hora(antiga)
      campanha(contexto_de_agora, 'Natal', frase: 'Natal às 15h')
      _nova, acao = responder_de_novo

      expect(acao).to include('no_lugar_de' => [antiga.pedido_id])
      expect(antiga.reload).to have_attributes(acao_estado: 'cancelada', corrigida?: true)
    end
  end

  describe 'o que o Guia lembra' do
    before { %w[A B].each_with_index { |frase, n| propor('DELETE inboxes/:id', id: n + 1, frase: "Apagar a caixa #{frase}") } }

    def em_andamento = Autonomia::Guide::Memorias::EmAndamento.new(account: conta, user: pessoa).bloco
    def feitos = Autonomia::Guide::Memorias::Feitos.new(account: conta, user: pessoa).bloco

    it 'lembra só das que a pessoa ainda não respondeu', :aggregate_failures do
      turno = responder
      expect(em_andamento).to include('Apagar a caixa A', 'Apagar a caixa B')

      recusar(turno)

      expect(em_andamento).to include('Apagar a caixa B')
      expect(em_andamento).not_to include('Apagar a caixa A')
      expect(feitos).to be_nil
    end
  end

  it 'com mais ações do que cabem na lembrança, a que está à vista continua nela', :aggregate_failures do
    7.times { |n| propor('DELETE inboxes/:id', id: n + 1, frase: "Apagar a caixa #{n + 1}") }
    responder
    bloco = Autonomia::Guide::Memorias::EmAndamento.new(account: conta, user: pessoa).bloco

    expect(bloco).to include('Apagar a caixa 1', '- e mais 2')
  end

  describe Autonomia::Guide::AcaoConfirmada do
    it 'o "Não" não desfaz um "Sim" que já começou, nem vale para outra pessoa', :aggregate_failures do
      propor('DELETE inboxes/:id', id: 1)
      turno = responder
      recusar(turno, quem: create(:user, account: conta))
      expect(turno.reload.acao_estado).to be_nil

      turno.update!(acao_estado: 'comecou')
      recusar(turno)
      expect(turno.reload.acao_estado).to eq('comecou')
    end
  end
end
