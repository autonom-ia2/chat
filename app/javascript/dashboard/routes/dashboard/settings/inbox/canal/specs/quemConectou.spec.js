import { contaLigada, dataDaConexao, fraseDaConexao } from '../quemConectou';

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

  it('data no idioma, com o ano só quando é de outro ano', () => {
    expect(dataDaConexao('2026-10-02T12:00:00Z', 'pt_BR', hoje)).toBe(
      '2 de outubro'
    );
    expect(dataDaConexao('2025-10-02T12:00:00Z', 'pt_BR', hoje)).toBe(
      '2 de outubro de 2025'
    );
    expect(dataDaConexao('nada', 'pt_BR', hoje)).toBe('');
  });

  it('com a pessoa, quem saiu e sem o dado', () => {
    const em = '2026-10-02T12:00:00Z';
    expect(
      fraseDaConexao({
        conta: '@loja',
        quem: { em, nome: 'Bruno Lima', na_equipe: true },
        idioma: 'pt_BR',
        hoje,
      })
    ).toEqual({
      chave: 'POR',
      valores: { conta: '@loja', pessoa: 'Bruno Lima', data: '2 de outubro' },
    });
    expect(
      fraseDaConexao({
        conta: '@loja',
        quem: { em, nome: null, na_equipe: false },
        idioma: 'pt_BR',
        hoje,
      })
    ).toEqual({
      chave: 'POR_QUEM_SAIU',
      valores: { conta: '@loja', data: '2 de outubro' },
    });
    expect(fraseDaConexao({ conta: '@loja', quem: null })).toEqual({
      chave: null,
      valores: { conta: '@loja' },
    });
  });
});
