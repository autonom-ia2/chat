import { voltarDaChave } from '../voltarDaChave';

describe('voltarDaChave (#3508)', () => {
  it('a conversa, pelo número', () => {
    expect(voltarDaChave('42', '1')).toEqual({
      tipo: 'conversa',
      conversa: 42,
      rota: {
        name: 'inbox_conversation',
        params: { accountId: '1', conversation_id: 42 },
      },
    });
  });

  it('a página Ligações', () => {
    expect(voltarDaChave('ligacoes', '1')).toMatchObject({
      tipo: 'ligacoes',
      rota: { name: 'calls_dashboard_index' },
    });
  });

  it('outra tela do próprio painel, pelo caminho (#3530)', () => {
    expect(voltarDaChave('/app/accounts/1/agents/7', '1')).toEqual({
      tipo: 'caminho',
      rota: '/app/accounts/1/agents/7',
    });
  });

  it('qualquer outro valor não volta para lugar nenhum', () => {
    [
      '',
      undefined,
      '0',
      '-3',
      '4.5',
      '42abc',
      'https://x',
      '//x/app/accounts/1',
      '/app/accounts/2/agents/7',
      '/app/accounts/12/agents/7',
      ['42'],
    ].forEach(valor => expect(voltarDaChave(valor, '1')).toBeNull());
  });
});
