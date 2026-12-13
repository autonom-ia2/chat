import { contaLigada, dataDaConexao, fraseDaConexao } from '../quemConectou';

// A data volta com espaços que não quebram; o teste compara com espaços comuns.
const comum = texto => texto.replaceAll('\u00a0', ' ');

// #3717 — quem conectou o Instagram e o Telegram, sem nome inventado.
describe('quemConectou', () => {
  const hoje = new Date(2026, 11, 13);

  it('pega a conta do Instagram e o robô do Telegram, com @ uma vez só', () => {
    expect(
      contaLigada({ channel_type: 'Channel::Instagram', provider_name: 'loja' })
    ).toEqual({ tipo: 'INSTAGRAM', conta: '@loja' });
    expect(
      contaLigada({ channel_type: 'Channel::Telegram', bot_name: '@loja_bot' })
    ).toEqual({ tipo: 'TELEGRAM', conta: '@loja_bot' });
  });

  it('outros canais, ou sem a conta, ficam sem linha', () => {
    expect(contaLigada({ channel_type: 'Channel::Api' })).toBeNull();
    expect(contaLigada({ channel_type: 'Channel::Instagram' })).toBeNull();
    expect(contaLigada(undefined)).toBeNull();
  });

  it('a data não se parte: espaços que não quebram', () => {
    expect(
      dataDaConexao('2026-10-02T12:00:00Z', { idioma: 'pt_BR', hoje })
    ).not.toContain(' ');
  });

  it('data no idioma, com o ano só quando é de outro ano', () => {
    expect(
      comum(dataDaConexao('2026-10-02T12:00:00Z', { idioma: 'pt_BR', hoje }))
    ).toBe('2 de outubro');
    expect(
      comum(dataDaConexao('2025-10-02T12:00:00Z', { idioma: 'pt_BR', hoje }))
    ).toBe('2 de outubro de 2025');
    expect(dataDaConexao('nada', { idioma: 'pt_BR', hoje })).toBe('');
  });

  it('o dia é o do fuso da caixa, não o do navegador', () => {
    // 02:30Z do dia 2 ainda é dia 1 em São Paulo.
    expect(
      comum(
        dataDaConexao('2026-10-02T02:30:00Z', {
          idioma: 'pt_BR',
          hoje,
          fuso: 'America/Sao_Paulo',
        })
      )
    ).toBe('1 de outubro');
    expect(
      comum(
        dataDaConexao('2026-10-02T02:30:00Z', {
          idioma: 'pt_BR',
          hoje,
          fuso: 'Fuso/Inventado',
        })
      )
    ).not.toBe('');
  });

  it('com a pessoa, quem saiu e sem o dado', () => {
    const em = '2026-10-02T12:00:00Z';
    expect(
      fraseDaConexao({
        quem: { em, nome: 'Bruno Lima', na_equipe: true },
        idioma: 'pt_BR',
        hoje,
      })
    ).toEqual({
      chave: 'POR',
      valores: { pessoa: 'Bruno Lima', data: '2\u00a0de\u00a0outubro' },
    });
    expect(
      fraseDaConexao({
        quem: { em, nome: null, na_equipe: false },
        idioma: 'pt_BR',
        hoje,
      })
    ).toEqual({
      chave: 'POR_QUEM_SAIU',
      valores: { data: '2\u00a0de\u00a0outubro' },
    });
    expect(fraseDaConexao({ quem: null })).toBeNull();
  });
});
