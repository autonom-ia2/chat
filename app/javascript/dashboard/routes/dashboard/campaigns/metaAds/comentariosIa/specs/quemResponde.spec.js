import { comEscolhido, podeSeguir, soComeca } from '../quemResponde';
import { ANA, BIA, rede } from './painelDoCuidado';

// #3306: quem escreve as respostas, rede por rede.
describe('quemResponde', () => {
  const facebook = (extra = {}) =>
    rede({ network: 'facebook', agente: BIA, direct: null, ...extra });

  it('o escolhido vale para todas as redes, e "atende o direct" é de cada uma', () => {
    const redes = comEscolhido([rede(), facebook()], [ANA, BIA], ANA.id);

    expect(redes.map(item => item.agente.name)).toEqual(['Ana', 'Ana']);
    expect(redes.map(item => item.agente.atende_direct)).toEqual([true, false]);
    expect(redes.map(soComeca)).toEqual([false, true]);
  });

  it('escolher um agente resolve o que é do agente, nunca o que é da conta ou da caixa', () => {
    const motivos = ['sem_porta', 'porta_parada', 'sem_chave', 'sem_caixa'];
    const redes = comEscolhido(
      motivos.map(motivo => rede({ motivo })),
      [BIA],
      BIA.id
    );

    expect(redes.map(item => item.motivo)).toEqual([
      null,
      null,
      'sem_chave',
      'sem_caixa',
    ]);
  });

  it('sem escolha, ou com um escolhido que não responde mais, vale o que o servidor diz', () => {
    const redes = [rede({ motivo: 'porta_parada' })];

    expect(comEscolhido(redes, [BIA], null)).toBe(redes);
    expect(comEscolhido(redes, [BIA], 99)).toBe(redes);
  });

  it('basta uma rede que responda para seguir; sem agente, só o privado segue', () => {
    const sem = rede({ motivo: 'sem_porta', agente: null });

    expect(podeSeguir([sem, facebook()], true)).toBe(true);
    expect(podeSeguir([sem], true)).toBe(false);
    expect(podeSeguir([sem], false)).toBe(true);
    expect(podeSeguir([rede({ motivo: 'sem_chave' })], false)).toBe(false);
  });
});
