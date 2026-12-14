require 'rails_helper'

# #3505 — o horário da equipe (as pessoas) que a corretora escolhe: conferido sem regex, lido no fuso da conta e escrito
# para a instrução (só o horário) e para o contexto do turno (a situação de agora).
RSpec.describe Autonomia::Agents::HorarioDaEquipe do
  let(:zona) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  # Seg. a sex. 09:00–18:00, sábado 09:00–12:00, domingo fechado.
  let(:semana) { (1..5).map { |n| dia(n, abre: [9, 0], fecha: [18, 0]) } + [dia(6, abre: [9, 0], fecha: [12, 0]), dia(0)] }

  def dia(numero, abre: nil, fecha: nil, dia_todo: false)
    return { 'day_of_week' => numero, 'closed_all_day' => true } if abre.nil? && !dia_todo
    return { 'day_of_week' => numero, 'open_all_day' => true } if dia_todo

    { 'day_of_week' => numero, 'open_hour' => abre[0], 'open_minutes' => abre[1], 'close_hour' => fecha[0],
      'close_minutes' => fecha[1] }
  end

  def horario(linhas = semana, quando:)
    described_class.new(described_class.conferir(linhas), fuso: zona, agora: zona.local(*quando))
  end

  describe '.conferir' do
    it 'devolve os 7 dias limpos, com o dia que não veio fechado' do
      dias = described_class.conferir([dia(1, abre: %w[9 30], fecha: [18, 0])])

      expect(dias.size).to eq(7)
      expect(dias[1]).to include('closed_all_day' => false, 'open_hour' => 9, 'open_minutes' => 30, 'close_hour' => 18)
      expect(dias[0]['closed_all_day']).to be(true)
    end

    it 'o dia todo vai de 00:00 a 23:59' do
      expect(described_class.conferir([dia(3, dia_todo: true)])[3])
        .to include('open_all_day' => true, 'open_hour' => 0, 'close_hour' => 23, 'close_minutes' => 59)
    end

    it 'recusa: nenhum dia aberto, fecha antes de abrir, hora fora do dia, dia repetido ou fora da semana, texto solto' do
      [
        [dia(1)],
        [dia(1, abre: [18, 0], fecha: [9, 0])],
        [dia(1, abre: [9, 0], fecha: [9, 0])],
        [dia(1, abre: [9, 0], fecha: [24, 0])],
        [dia(1, abre: ['nove', 0], fecha: [18, 0])],
        [dia(1, abre: [9, 0], fecha: [18, 0]), dia(1, abre: [9, 0], fecha: [12, 0])],
        [dia(7, abre: [9, 0], fecha: [18, 0])],
        [],
        'seg a sex'
      ].each { |linhas| expect(described_class.conferir(linhas)).to be_nil, linhas.inspect }
    end
  end

  describe 'agora e a próxima abertura (fuso da conta)' do
    it 'terça 10h: no horário' do
      expect(horario(quando: [2026, 12, 8, 10, 0]).aberta_agora).to be(true)
    end

    it 'às 18:00 já fechou e volta amanhã às 09:00' do
      equipe = horario(quando: [2026, 12, 8, 18, 0])
      expect(equipe.aberta_agora).to be(false)
      expect(equipe.proxima_abertura).to eq(zona.local(2026, 12, 9, 9, 0))
    end

    it 'sábado 13h: volta na segunda (pula o domingo fechado)' do
      expect(horario(quando: [2026, 12, 12, 13, 0]).proxima_abertura).to eq(zona.local(2026, 12, 14, 9, 0))
    end

    it 'o dia todo cobre até 23:59' do
      expect(horario([dia(2, dia_todo: true)], quando: [2026, 12, 8, 23, 59]).aberta_agora).to be(true)
    end

    it 'dia comum que fecha às 23:59 cobre até a meia-noite' do
      expect(horario([dia(2, abre: [20, 0], fecha: [23, 59])], quando: [2026, 12, 8, 23, 59]).aberta_agora).to be(true)
    end

    it 'só hoje aberto e já fechou: volta daqui a 7 dias' do
      equipe = horario([dia(2, abre: [9, 0], fecha: [12, 0])], quando: [2026, 12, 8, 13, 0])
      expect(equipe.proxima_abertura).to eq(zona.local(2026, 12, 15, 9, 0))
    end
  end

  describe '#texto_para_a_instrucao' do
    it 'agrupa os dias em sequência com as mesmas horas, igual a qualquer hora do dia' do
      texto = 'segunda a sexta, das 09:00 às 18:00; sábado, das 09:00 às 12:00 (no fuso da conta)'
      expect(horario(quando: [2026, 12, 8, 10, 0]).texto_para_a_instrucao).to eq(texto)
      expect(horario(quando: [2026, 12, 8, 22, 10]).texto_para_a_instrucao).to eq(texto)
    end

    it 'dois dias e o dia todo' do
      linhas = [dia(6, dia_todo: true), dia(0, dia_todo: true)]
      expect(horario(linhas, quando: [2026, 12, 12, 10, 0]).dias_por_extenso).to eq('sábado e domingo, o dia todo')
    end
  end

  describe '#situacao_agora' do
    it 'no horário' do
      expect(horario(quando: [2026, 12, 8, 10, 0]).situacao_agora)
        .to eq('HORÁRIO DA EQUIPE NESTE TURNO: a equipe está no horário de atendimento.')
    end

    it 'fora do horário diz quando a equipe volta, como o aviso do turno' do
      expect(horario(quando: [2026, 12, 8, 22, 10]).situacao_agora)
        .to end_with('a equipe está fora do horário de atendimento e volta amanhã (quarta-feira, 09/12) às 09:00.')
    end
  end

  describe '.texto_do_agente e .contexto_do_turno' do
    let(:account) { build_stubbed(:account) }

    it 'não informado e sem contexto para quem ainda não escolheu' do
      agente = Autonomia::Agents::Agent.new(account: account, config: { 'contratado' => { 'modelo' => 'seguro_viagem_universal' } })
      expect(described_class.texto_do_agente(agente)).to eq('não informado')
      expect(described_class.contexto_do_turno(agente)).to be_nil
    end
  end

  # #3504: a Lia guarda as linhas dela em outra chave e lê o horário por aqui.
  describe '.de' do
    let(:account) { build_stubbed(:account) }

    it 'lê as linhas de qualquer agente, no fuso da conta' do
      allow(Autonomia::FerramentasProntas).to receive(:fuso_da_conta).with(account).and_return(zona)

      horario = described_class.de(semana, account)

      expect(horario.fuso).to eq(zona)
      expect(horario.texto_para_a_instrucao).to start_with('segunda a sexta, das 09:00 às 18:00')
    end

    it 'nil sem linhas que valham' do
      expect(described_class.de(nil, account)).to be_nil
      expect(described_class.de([dia(1)], account)).to be_nil
    end
  end
end
