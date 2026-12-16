import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ContratadoCartao from '../../components/ContratadoCartao.vue';
import ProntosParaContratar from '../../components/ProntosParaContratar.vue';
import FaixaDoPlano from '../../components/pagina/FaixaDoPlano.vue';
import ContratadoNaPagina from '../../components/pagina/ContratadoNaPagina.vue';
import {
  comProprio,
  faixaDoPlano,
  iconeDoPreco,
  linhaDoPreco,
  mostraFaixa,
  precoDoPlano,
  notaAntesDeCriar,
  okAntesDaSenha,
  testeGratis,
} from '../../utils/planoDoContratado';

// #3719: a página do admin monta a confirmação da cobrança (o Dialog lê a direção do texto na store).
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => false) };
});
const contratadosApi = vi.hoisted(() => ({
  plano: vi.fn(),
  aceitar: vi.fn(),
  parar: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/contratados', () => ({
  default: contratadosApi,
}));

vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => true) }) };
});

// #3270 — o preço e o período grátis do agente contratado, como o servidor manda (Contratados::Gratis.para_tela). A
// tela não guarda número nenhum: os dias, o valor e a moeda vêm do plano, e o valor sai pelo Intl. Cópia real (pt_BR).
const i18n = withFullI18n('pt_BR');
const { t, te } = i18n.global;

const UNIVERSAL = 'seguro_viagem_universal';
const plano = (extra = {}) => ({
  dias_gratis: 7,
  preco_mensal_centavos: 19700,
  moeda: 'BRL',
  situacao: 'gratis',
  dias_restantes: 7,
  ...extra,
});

// O Intl separa "R$" do valor com espaço sem quebra; o texto da tela é o mesmo, com o espaço comum.
const semNbsp = texto => texto.replaceAll(' ', ' ');

describe('planoDoContratado (#3270)', () => {
  it('formats the monthly price from cents, in the panel language', () => {
    expect(semNbsp(precoDoPlano(plano(), 'pt_BR'))).toBe('R$ 197,00');
  });

  it('uses the values the server sends, never fixed ones', () => {
    // Conta que nunca contratou: o servidor manda os dias inteiros do modelo em `dias_restantes`.
    const outro = plano({
      dias_gratis: 14,
      dias_restantes: 14,
      preco_mensal_centavos: 25050,
    });

    expect(semNbsp(linhaDoPreco(t, outro, 'pt_BR'))).toBe(
      '14 dias grátis. Depois, R$ 250,50 por mês, só com o seu OK.'
    );
  });

  it('price line: free days, then the price', () => {
    expect(semNbsp(linhaDoPreco(t, plano(), 'pt_BR'))).toBe(
      '7 dias grátis. Depois, R$ 197,00 por mês, só com o seu OK.'
    );
  });

  it('price line for an account that already used the free days: only the price', () => {
    const pausado = plano({ situacao: 'pausado', dias_restantes: null });

    expect(semNbsp(linhaDoPreco(t, pausado, 'pt_BR'))).toBe(
      'R$ 197,00 por mês. Os dias grátis já foram usados.'
    );
  });

  it('price icon: the gift while there are free days, the tag when they were used', () => {
    expect(iconeDoPreco(plano())).toBe('i-lucide-gift');
    expect(iconeDoPreco(plano({ situacao: 'liberado' }))).toBe('i-lucide-gift');
    expect(iconeDoPreco(plano({ situacao: 'pausado' }))).toBe('i-lucide-tag');
    expect(iconeDoPreco(plano({ situacao: 'pagando' }))).toBe('i-lucide-tag');
  });

  it('price line for an account in the middle of the free days: the days left, only with the OK', () => {
    expect(
      semNbsp(linhaDoPreco(t, plano({ dias_restantes: 3 }), 'pt_BR'))
    ).toBe('Faltam 3 dias grátis. Depois, R$ 197,00 por mês, só com o seu OK.');
    expect(
      semNbsp(linhaDoPreco(t, plano({ dias_restantes: 1 }), 'pt_BR'))
    ).toBe('Falta 1 dia grátis. Depois, R$ 197,00 por mês, só com o seu OK.');
  });

  it('price line on the last free day: today is the last one', () => {
    expect(
      semNbsp(linhaDoPreco(t, plano({ dias_restantes: 0 }), 'pt_BR'))
    ).toBe(
      'Hoje é o último dia grátis. Depois, R$ 197,00 por mês, só com o seu OK.'
    );
  });

  it('price line for an account that never hired (all the free days left): the full offer', () => {
    expect(
      semNbsp(linhaDoPreco(t, plano({ dias_restantes: 7 }), 'pt_BR'))
    ).toBe('7 dias grátis. Depois, R$ 197,00 por mês, só com o seu OK.');
  });

  it('no plan, no line', () => {
    expect(linhaDoPreco(t, null, 'pt_BR')).toBe('');
  });

  // #3719: "Zero = sem cobrança". O servidor manda a conta de preço 0 como liberada; a tela nunca mostra "R$ 0,00".
  it('price line for an unlocked account: no price, no free days; price 0 says "for now"', () => {
    const liberado = { situacao: 'liberado', dias_restantes: null };

    expect(
      linhaDoPreco(
        t,
        plano({ ...liberado, liberado_por: 'liberacao' }),
        'pt_BR'
      )
    ).toBe('Sem cobrança para você');
    expect(
      linhaDoPreco(
        t,
        plano({
          ...liberado,
          preco_mensal_centavos: 0,
          liberado_por: 'preco_zero',
        }),
        'pt_BR'
      )
    ).toBe('Sem cobrança por enquanto. Só cobra com o seu OK.');
  });

  it('an unlocked account at price 0 has no banner, so "R$ 0,00" never shows', () => {
    const zero = plano({
      situacao: 'liberado',
      dias_restantes: null,
      preco_mensal_centavos: 0,
    });

    expect(mostraFaixa(zero)).toBe(false);
    expect(faixaDoPlano(t, zero, 'pt_BR', { admin: true })).toBeNull();
  });

  it('banner during the free period: days left and the OK with the price after', () => {
    const faixa = faixaDoPlano(t, plano({ dias_restantes: 3 }), 'pt_BR', {
      nome: 'Bia',
      admin: true,
    });

    expect(faixa.situacao).toBe('gratis');
    expect(faixa.papel).toBe('status');
    expect(faixa.titulo).toBe('Faltam 3 dias grátis');
    expect(semNbsp(faixa.texto)).toBe(
      'Para Bia continuar depois, toque em OK: R$ 197,00 por mês na fatura da Hub2You.'
    );
    expect(faixa.acao).toBe('aceitar');
  });

  // #3719: o plano acabou de sair do preço 0. A faixa diz por que a cobrança começou.
  it('banner after the price left 0: says the agent now has a price, with the OK', () => {
    const saiu = plano({
      dias_restantes: 3,
      preco_mensal_centavos: 29700,
      saiu_do_zero: true,
    });
    const faixa = faixaDoPlano(t, saiu, 'pt_BR', { nome: 'Bia', admin: true });

    expect(faixa.situacao).toBe('saiu');
    expect(faixa.papel).toBe('status');
    expect(faixa.titulo).toBe('Bia agora tem preço: faltam 3 dias grátis');
    expect(semNbsp(faixa.texto)).toBe(
      'Para Bia continuar depois, toque em OK: R$ 297,00 por mês na fatura da Hub2You.'
    );
    expect(faixa.acao).toBe('aceitar');

    const soVe = faixaDoPlano(t, saiu, 'pt_BR', {
      nome: 'Bia',
      quemResolve: ['Ana Souza'],
    });
    expect(soVe.acao).toBeNull();
    expect(semNbsp(soVe.texto)).toBe(
      'Para Bia continuar depois, quem administra a conta precisa tocar em OK: R$ 297,00 por mês na fatura da Hub2You.'
    );
    expect(soVe.recado).toBe(
      'Oi! Bia agora tem preço e faltam 3 dias grátis. Para Bia continuar, é só tocar em "OK, quero continuar" na página de Bia, em Agentes.'
    );
  });

  it('after the price left 0 with 0 free days: the last-day alert says why in the title', () => {
    const saiu = plano({ dias_restantes: 0, saiu_do_zero: true });
    const ultimo = faixaDoPlano(t, saiu, 'pt_BR', { nome: 'Bia', admin: true });
    expect(ultimo.situacao).toBe('ultimo_dia');
    expect(ultimo.papel).toBe('alert');
    expect(ultimo.titulo).toBe(
      'Bia agora tem preço: hoje é o último dia grátis'
    );
    expect(semNbsp(ultimo.texto)).toBe(
      'À meia-noite Bia pausa, e quem chamar fica com a sua equipe. Para continuar: R$ 197,00 por mês na fatura da Hub2You.'
    );

    const soVe = faixaDoPlano(t, saiu, 'pt_BR', {
      nome: 'Bia',
      quemResolve: ['Ana Souza'],
    });
    expect(soVe.recado).toBe(
      'Oi! Bia agora tem preço e hoje é o último dia grátis. Para Bia continuar, é só tocar em "OK, quero continuar" na página de Bia, em Agentes.'
    );

    const umDia = faixaDoPlano(
      t,
      plano({ dias_restantes: 1, saiu_do_zero: true }),
      'pt_BR',
      { nome: 'Bia' }
    );
    expect(umDia.titulo).toBe('Bia agora tem preço: falta 1 dia grátis');
  });

  it('banner with one free day left says one day', () => {
    const faixa = faixaDoPlano(t, plano({ dias_restantes: 1 }), 'pt_BR');

    expect(faixa.titulo).toBe('Falta 1 dia grátis');
  });

  it('banner on the last free day (0 days left) is an alert: it pauses at midnight', () => {
    const faixa = faixaDoPlano(t, plano({ dias_restantes: 0 }), 'pt_BR', {
      nome: 'Bia',
      admin: true,
    });

    expect(faixa.situacao).toBe('ultimo_dia');
    expect(faixa.papel).toBe('alert');
    expect(faixa.titulo).toBe('Hoje é o último dia grátis');
    expect(semNbsp(faixa.texto)).toBe(
      'À meia-noite Bia pausa, e quem chamar fica com a sua equipe. Para continuar: R$ 197,00 por mês na fatura da Hub2You.'
    );
  });

  it('#3719: with the OK during the free days, all set and the stop', () => {
    const faixa = faixaDoPlano(
      t,
      plano({
        dias_restantes: 3,
        ultimo_dia_gratis: '2026-12-14',
        aceite: {
          por: 'Ana',
          em: '2026-12-11T10:00:00Z',
          cobra_desde: '2026-12-15',
        },
      }),
      'pt_BR',
      { nome: 'Bia', admin: true }
    );

    expect(faixa.situacao).toBe('aceito');
    expect(faixa.titulo).toBe(
      'Tudo certo: Bia continua depois dos dias grátis'
    );
    expect(semNbsp(faixa.texto)).toBe(
      'Grátis até 14/12. A partir de 15/12, R$ 197,00 por mês na fatura da Hub2You.'
    );
    expect(faixa.acao).toBe('parar');
    expect(faixa.rotuloAcao).toBe('Parar a cobrança');
  });

  it('#3719: with the OK, who does not manage the account and has no names reads who handles it, never a blank', () => {
    const faixa = faixaDoPlano(
      t,
      plano({
        dias_restantes: 3,
        ultimo_dia_gratis: '2026-12-14',
        aceite: {
          por: 'Ana',
          em: '2026-12-11T10:00:00Z',
          cobra_desde: '2026-12-15',
        },
      }),
      'pt_BR',
      { nome: 'Bia' }
    );

    expect(faixa.texto).toBe(
      'Grátis até 14/12. Quem cuida da cobrança é quem administra a conta.'
    );
  });

  it('#3719: paying, a quiet line with the stop', () => {
    const faixa = faixaDoPlano(
      t,
      plano({
        situacao: 'pagando',
        dias_restantes: null,
        aceite: {
          por: 'Ana',
          em: '2026-12-11T10:00:00Z',
          cobra_desde: '2026-12-15',
        },
      }),
      'pt_BR',
      { nome: 'Bia', admin: true }
    );

    expect(faixa.discreta).toBe(true);
    expect(semNbsp(faixa.texto)).toBe(
      'Bia: R$ 197,00 por mês na fatura da Hub2You.'
    );
    expect(faixa.acao).toBe('parar');
  });

  // #3807: o OK com a senha do Aggilizador recusada. Nada é cobrado até o agente voltar a cotar: sem data.
  const esperando = (extra = {}) =>
    plano({
      situacao: 'pagando',
      dias_restantes: null,
      ultimo_dia_gratis: '2026-12-09',
      aceite: {
        por: 'Ana',
        em: '2026-12-11T10:00:00Z',
        cobra_desde: null,
        espera_conexao: true,
      },
      ...extra,
    });

  it('#3807: OK with the Aggilizador password rejected: a quiet line, nothing charged until it quotes again, with the stop', () => {
    const faixa = faixaDoPlano(t, esperando(), 'pt_BR', {
      nome: 'Duda',
      admin: true,
      naCotacao: true,
    });

    expect(faixa.situacao).toBe('espera');
    expect(faixa.discreta).toBe(true);
    expect(semNbsp(faixa.texto)).toBe(
      'Nada é cobrado até Duda voltar a cotar. Depois, R$ 197,00 por mês na fatura da Hub2You.'
    );
    expect(faixa.acao).toBe('parar');
    expect(faixa.rotuloAcao).toBe('Parar a cobrança');
  });

  it('#3807: who does not manage the account reads the same line, with no button', () => {
    const faixa = faixaDoPlano(t, esperando(), 'pt_BR', { nome: 'Duda' });

    expect(faixa.discreta).toBe(true);
    expect(faixa.acao).toBeNull();
    expect(faixa.recado).toBe('');
  });

  it('#3807: OK during the free days with the password rejected: free until the end, then only when it quotes again', () => {
    const faixa = faixaDoPlano(
      t,
      esperando({ situacao: 'gratis', dias_restantes: 3 }),
      'pt_BR',
      { nome: 'Duda', admin: true, naCotacao: true }
    );

    expect(faixa.situacao).toBe('aceito');
    expect(semNbsp(faixa.texto)).toBe(
      'Grátis até 09/12. Depois, você só paga quando Duda voltar a cotar: R$ 197,00 por mês na fatura da Hub2You.'
    );
  });

  it('#3807: right after the OK in the pause, says it is back, and that it only quotes with the new password', () => {
    const faixa = faixaDoPlano(t, esperando(), 'pt_BR', {
      nome: 'Duda',
      admin: true,
      voltou: true,
    });

    expect(faixa.situacao).toBe('voltou');
    expect(semNbsp(faixa.texto)).toBe(
      'Falta só a senha nova do Aggilizador para Duda voltar a cotar. Até lá, nada é cobrado.'
    );
    // Nada é cobrado: "Parar a cobrança" é um link discreto, não um botão do peso do OK.
    expect(faixa.acao).toBe('parar');
    expect(faixa.pararDiscreto).toBe(true);
  });

  it('#3807: back to quoting, the server sends the day: the paying line again', () => {
    const faixa = faixaDoPlano(
      t,
      esperando({
        aceite: {
          por: 'Ana',
          cobra_desde: '2026-12-20',
          espera_conexao: false,
        },
      }),
      'pt_BR',
      { nome: 'Duda', admin: true, naCotacao: true }
    );

    expect(faixa.situacao).toBe('pagando');
    expect(faixa.acao).toBe('parar');
    expect(faixa.pararDiscreto).toBe(false);
  });

  it('#3719: stopped while paying, until when it answers and the continue', () => {
    const faixa = faixaDoPlano(
      t,
      plano({
        situacao: 'pagando',
        dias_restantes: null,
        parada: {
          por: 'Ana',
          em: '2027-01-05T09:30:00Z',
          atende_ate: '2027-01-18',
        },
      }),
      'pt_BR',
      { nome: 'Bia', admin: true }
    );

    expect(faixa.situacao).toBe('parou');
    expect(faixa.titulo).toBe('Bia atende até 18/01 e depois pausa');
    expect(faixa.texto).toBe(
      'Ana parou a cobrança em 05/01: depois de 18/01, nada mais é cobrado. Mudou de ideia? Toque em "Continuar com Bia": segue sem pausa, com a cobrança a partir de 19/01.'
    );
    expect(faixa.acao).toBe('aceitar');
    expect(faixa.rotuloAcao).toBe('Continuar com Bia');
  });

  it('#3719: paused after a stop says the charge was stopped', () => {
    const faixa = faixaDoPlano(
      t,
      plano({
        situacao: 'pausado',
        dias_restantes: null,
        parada: {
          por: 'Ana',
          em: '2027-01-05T09:30:00Z',
          atende_ate: '2027-01-18',
        },
      }),
      'pt_BR',
      { nome: 'Bia', admin: true }
    );

    expect(faixa.titulo).toBe('Bia está em pausa: a cobrança foi parada');
  });

  it('#3719: who does not manage the account reads who decides and gets the message, with no button', () => {
    const faixa = faixaDoPlano(t, plano({ dias_restantes: 4 }), 'pt_BR', {
      nome: 'Bia',
      admin: false,
      quemResolve: ['Ana Souza', 'Bruno Lima'],
    });

    expect(faixa.acao).toBeNull();
    expect(faixa.pedido).toBe(
      'Quem administra a conta é Ana Souza ou Bruno Lima. Mande este recado:'
    );
    expect(semNbsp(faixa.texto)).toBe(
      'Para Bia continuar depois, quem administra a conta precisa tocar em OK: R$ 197,00 por mês na fatura da Hub2You.'
    );
    expect(faixa.recado).toBe(
      'Oi! Faltam 4 dias grátis de Bia. Para Bia continuar depois, é só tocar em "OK, quero continuar" na página de Bia, em Agentes.'
    );
  });

  it('#3719: on the Cotação page, the message points to that page, where the button is', () => {
    const faixa = faixaDoPlano(
      t,
      plano({ situacao: 'pausado', dias_restantes: null }),
      'pt_BR',
      { nome: 'Duda', naCotacao: true }
    );

    expect(faixa.recado).toBe(
      'Oi! Duda está em pausa. Para Duda voltar a atender, é só tocar em "OK, quero continuar" na página Cotação.'
    );
  });

  it('#3719: the pause on Quoting is the top card, with the reason in the title and the price apart', () => {
    const pausado = plano({ situacao: 'pausado', dias_restantes: null });
    const naCotacao = faixaDoPlano(t, pausado, 'pt_BR', {
      nome: 'Duda',
      admin: true,
      naCotacao: true,
    });

    expect(naCotacao.cartao).toBe(true);
    expect(naCotacao.titulo).toBe('Os dias grátis acabaram');
    expect(naCotacao.texto).not.toContain('R$');
    expect(naCotacao.preco).toContain('por mês na fatura da Hub2You');
    const noContratado = faixaDoPlano(t, pausado, 'pt_BR', { nome: 'Bia' });
    expect(noContratado.cartao).toBe(false);
    expect(noContratado.titulo).toBe(
      'Bia está em pausa: os dias grátis acabaram'
    );
  });

  it('#3807: the pause card with the password rejected says, before the OK, that it only charges once it quotes again', () => {
    const pausado = plano({
      situacao: 'pausado',
      dias_restantes: null,
      senha_recusada: true,
    });
    const admin = faixaDoPlano(t, pausado, 'pt_BR', {
      nome: 'Duda',
      admin: true,
      naCotacao: true,
      comPassos: true,
    });
    const soVe = faixaDoPlano(t, pausado, 'pt_BR', {
      nome: 'Duda',
      naCotacao: true,
    });

    expect(semNbsp(admin.preco)).toBe(
      'Você só paga quando Duda voltar a cotar: R$ 197,00 por mês na fatura da Hub2You.'
    );
    // Quem administra vê os dois passos juntos no cartão: o OK e a senha nova.
    expect(admin.texto).toContain('são dois passos');
    expect(admin.passos).toEqual({
      ok: 'Toque em OK, e Duda volta a atender na hora.',
      senha:
        'O Aggilizador não aceita mais a senha da corretora. Digite a nova, e Duda volta a cotar.',
      botaoSenha: 'Digitar a senha nova',
      notaSenha:
        'Não sabe a senha nova? Quem cuida do Aggilizador na sua corretora sabe.',
    });
    expect(soVe.passos).toBeNull();
    // A tela antiga não tem o campo da senha: o cartão fica sem os passos, com o texto que diz o que falta.
    const antiga = faixaDoPlano(t, pausado, 'pt_BR', {
      nome: 'Duda',
      admin: true,
      naCotacao: true,
    });
    expect(antiga.passos).toBeNull();
    expect(antiga.texto).toContain(
      'Para cotar, falta a senha nova do Aggilizador.'
    );
    // Quem não administra lê quem faz os dois passos, e o recado pede os dois toques, sem parênteses.
    expect(soVe.texto).toContain(
      'Para Duda voltar, quem administra a conta toca em OK e digita a senha nova do Aggilizador.'
    );
    expect(soVe.recado).toBe(
      'Oi! Duda está em pausa: o Aggilizador não aceita mais a senha da corretora. Toque em "OK, quero continuar" na página Cotação e depois em "Digitar a senha nova". Só cobra quando Duda voltar a cotar.'
    );
    // Na aba Conexão, o campo está logo abaixo do cartão: o passo 2 aponta para ele, sem botão e sem a nota.
    const naConexao = faixaDoPlano(t, pausado, 'pt_BR', {
      nome: 'Duda',
      admin: true,
      naCotacao: true,
      comPassos: true,
      senhaAbaixo: true,
    });
    expect(naConexao.passos).toEqual({
      ok: 'Toque em OK, e Duda volta a atender na hora.',
      senha:
        'Digite a senha nova do Aggilizador logo abaixo, e Duda volta a cotar.',
      botaoSenha: '',
      notaSenha: '',
    });
    // Na aba Conexão sem o campo (conferindo a senha que acabou de salvar), o passo 2 fica sem o botão, que não
    // levaria a lugar nenhum, e sem apontar para baixo.
    const conferindo = faixaDoPlano(t, pausado, 'pt_BR', {
      nome: 'Duda',
      admin: true,
      naCotacao: true,
      comPassos: true,
      naConexao: true,
    });
    expect(conferindo.passos.botaoSenha).toBe('');
    expect(conferindo.passos.senha).not.toContain('logo abaixo');
  });

  it('#3807: free days with the password rejected: the price comes with the condition, for who manages and who only sees', () => {
    const gratis = plano({ senha_recusada: true });
    expect(
      semNbsp(
        faixaDoPlano(t, gratis, 'pt_BR', { nome: 'Duda', admin: true }).texto
      )
    ).toBe(
      'Para Duda continuar depois, toque em OK: R$ 197,00 por mês, só quando Duda voltar a cotar.'
    );
    expect(
      semNbsp(faixaDoPlano(t, gratis, 'pt_BR', { nome: 'Duda' }).texto)
    ).toBe(
      'Para Duda continuar depois, quem administra a conta precisa tocar em OK: R$ 197,00 por mês, só quando Duda voltar a cotar.'
    );
    // Nos dias grátis, a senha tem o destaque e o OK fica em contorno.
    expect(
      faixaDoPlano(t, gratis, 'pt_BR', { nome: 'Duda', admin: true })
        .okEmContorno
    ).toBe(true);
    const ultimo = plano({ dias_restantes: 0, senha_recusada: true });
    const noUltimo = faixaDoPlano(t, ultimo, 'pt_BR', {
      nome: 'Duda',
      admin: true,
    });
    // No último dia, a senha nova não basta: sem o OK, o agente pausa à meia-noite. O OK volta a ser o botão cheio.
    expect(noUltimo.texto).toContain('mesmo com a senha nova');
    expect(noUltimo.texto).toContain('só quando Duda voltar a cotar');
    expect(noUltimo.okEmContorno).toBe(false);
    // O destaque da senha, no topo, cede o botão cheio ao OK só no último dia.
    expect(okAntesDaSenha(ultimo)).toBe(true);
    expect(okAntesDaSenha(gratis)).toBe(false);
    expect(okAntesDaSenha(plano({ dias_restantes: 0 }))).toBe(false);
    expect(faixaDoPlano(t, ultimo, 'pt_BR', { nome: 'Duda' }).texto).toContain(
      'mesmo com a senha nova'
    );
    expect(
      faixaDoPlano(t, plano(), 'pt_BR', { nome: 'Duda', admin: true })
        .okEmContorno
    ).toBe(false);
  });

  it('#3719: right after the OK in the pause, says once that the agent is back', () => {
    const faixa = faixaDoPlano(
      t,
      plano({
        situacao: 'pagando',
        dias_restantes: null,
        aceite: {
          por: 'Ana',
          em: '2026-12-11T10:00:00Z',
          cobra_desde: '2026-12-11',
        },
      }),
      'pt_BR',
      { nome: 'Bia', admin: true, voltou: true }
    );

    expect(faixa.situacao).toBe('voltou');
    expect(faixa.cor).toBe('teal');
    expect(faixa.discreta).toBe(false);
    expect(faixa.titulo).toBe('Pronto: Bia voltou a atender');
    expect(faixa.acao).toBe('parar');
  });

  it('banner when paused: what happened, with the OK for who manages the account', () => {
    const faixa = faixaDoPlano(
      t,
      plano({ situacao: 'pausado', dias_restantes: null }),
      'pt_BR',
      { nome: 'Bia', admin: true }
    );

    expect(faixa.situacao).toBe('pausado');
    expect(faixa.papel).toBe('alert');
    expect(faixa.titulo).toBe('Bia está em pausa: os dias grátis acabaram');
    expect(semNbsp(faixa.texto)).toBe(
      'Agora quem chama no WhatsApp é atendido pela sua equipe. Toque em OK e Bia volta na hora para as próximas conversas: R$ 197,00 por mês.'
    );
    expect(faixa.acao).toBe('aceitar');
    expect(faixa.rotuloAcao).toBe('OK, quero continuar');
  });

  it('released account (or no plan): no banner', () => {
    expect(
      faixaDoPlano(
        t,
        plano({ situacao: 'liberado', dias_restantes: null }),
        'pt_BR'
      )
    ).toBeNull();
    expect(faixaDoPlano(t, null, 'pt_BR')).toBeNull();
  });
});

describe('FaixaDoPlano (#3270)', () => {
  const montar = valor => mount(FaixaDoPlano, { props: { plano: valor } });

  it('shows the free period banner', () => {
    const wrapper = montar(plano({ dias_restantes: 5 }));

    const faixa = wrapper.get('[data-faixa-plano="gratis"]');
    expect(faixa.attributes('role')).toBe('status');
    expect(semNbsp(faixa.text())).toContain('Faltam 5 dias grátis');
  });

  it('shows the last-day banner', () => {
    const wrapper = montar(plano({ dias_restantes: 0 }));

    expect(wrapper.get('[data-faixa-plano="ultimo_dia"]').text()).toContain(
      'Hoje é o último dia grátis'
    );
  });

  it('shows the paused banner as an alert; the button asks to open the confirmation', async () => {
    const wrapper = mount(FaixaDoPlano, {
      props: {
        plano: plano({ situacao: 'pausado', dias_restantes: null }),
        nome: 'Bia',
        admin: true,
      },
    });

    const faixa = wrapper.get('[data-faixa-plano="pausado"]');
    expect(faixa.attributes('role')).toBe('alert');
    expect(faixa.text()).toContain('Bia está em pausa');
    await wrapper.get('[data-acao-plano="aceitar"]').trigger('click');
    expect(wrapper.emitted('acao')).toEqual([['aceitar']]);
  });

  it('#3807: on the Connection tab, step 2 points to the field below, with no button; the two steps keep the OK', async () => {
    const pausado = plano({
      situacao: 'pausado',
      dias_restantes: null,
      senha_recusada: true,
    });
    const props = {
      plano: pausado,
      nome: 'Duda',
      admin: true,
      naCotacao: true,
      comPassos: true,
    };
    const naAgente = mount(FaixaDoPlano, { props });
    expect(naAgente.find('[data-passo-senha]').exists()).toBe(true);

    const naConexao = mount(FaixaDoPlano, {
      props: { ...props, senhaAbaixo: true },
    });
    expect(naConexao.find('[data-passo-senha]').exists()).toBe(false);
    expect(naConexao.get('[data-passo-senha-texto]').text()).toContain(
      'Digite a senha nova do Aggilizador logo abaixo'
    );
    await naConexao.get('[data-acao-plano="aceitar"]').trigger('click');
    expect(naConexao.emitted('acao')).toEqual([['aceitar']]);
  });

  it('#3807: last free day with the password rejected: the OK is a filled button; on the other free days it is outlined', () => {
    const faixa = dias =>
      mount(FaixaDoPlano, {
        props: {
          plano: plano({ dias_restantes: dias, senha_recusada: true }),
          nome: 'Duda',
          admin: true,
        },
      }).get('[data-acao-plano="aceitar"]');

    expect(faixa(0).classes()).toContain('bg-n-blue-11');
    expect(faixa(3).classes()).not.toContain('bg-n-blue-11');
    expect(faixa(3).classes()).toContain('ring-n-blue-9');
  });

  it('#3807: right after the OK with the password rejected, "Stop charging" is a quiet link that still opens the stop', async () => {
    const wrapper = mount(FaixaDoPlano, {
      props: {
        plano: plano({
          situacao: 'pagando',
          dias_restantes: null,
          aceite: { por: 'Ana', cobra_desde: null, espera_conexao: true },
        }),
        nome: 'Duda',
        admin: true,
        voltou: true,
      },
    });

    const parar = wrapper.get('[data-acao-plano="parar"]');
    expect(parar.attributes('data-parar-discreto')).toBeDefined();
    await parar.trigger('click');
    expect(wrapper.emitted('acao')).toEqual([['parar']]);
  });

  it('who does not manage the account gets no button, only the message to copy', () => {
    const wrapper = mount(FaixaDoPlano, {
      props: {
        plano: plano({ situacao: 'pausado', dias_restantes: null }),
        nome: 'Bia',
        quemResolve: ['Ana Souza'],
      },
    });

    expect(wrapper.find('[data-acao-plano]').exists()).toBe(false);
    expect(wrapper.get('[data-pedido-plano]').text()).toContain('Ana Souza');
    expect(wrapper.get('[data-recado-plano]').text()).toContain(
      'Bia está em pausa'
    );
    expect(wrapper.find('[data-copiar-recado]').exists()).toBe(true);
  });

  it('shows during the free period, the pause and while paying', () => {
    expect(mostraFaixa(plano())).toBe(true);
    expect(mostraFaixa(plano({ situacao: 'pausado' }))).toBe(true);
    expect(mostraFaixa(plano({ situacao: 'pagando' }))).toBe(true);
    expect(mostraFaixa(plano({ situacao: 'liberado' }))).toBe(false);
    expect(mostraFaixa(null)).toBe(false);
  });
});

describe('ContratadoNaPagina with the plan (#3270)', () => {
  const montar = valor =>
    mount(ContratadoNaPagina, {
      props: {
        nome: 'Bia',
        agente: {
          id: 7,
          contratado: {
            modelo: UNIVERSAL,
            nome_corretora: 'Corretora Exemplo',
            acesso: { estado: 'ok' },
            plano: valor,
          },
        },
      },
    });

  it('puts the banner first on the page', () => {
    const wrapper = montar(plano({ dias_restantes: 2 }));

    const faixa = wrapper.get('[data-faixa-plano="gratis"]');
    expect(semNbsp(faixa.text())).toContain('Faltam 2 dias grátis');
    const html = wrapper.html();
    expect(html.indexOf('data-faixa-plano')).toBeLessThan(
      html.indexOf('data-acesso-do-contratado')
    );
  });

  it('released account: no banner', () => {
    const wrapper = montar(
      plano({ situacao: 'liberado', dias_restantes: null })
    );

    expect(wrapper.find('[data-faixa-plano]').exists()).toBe(false);
  });

  it('old answer without a plan: no banner', () => {
    expect(montar(undefined).find('[data-faixa-plano]').exists()).toBe(false);
  });
});

describe('ContratadoCartao with the price (#3270)', () => {
  it('shows the price line from the plan, with the gift icon', () => {
    const wrapper = mount(ContratadoCartao, {
      props: { modelo: UNIVERSAL, plano: plano() },
    });

    const linha = wrapper.get('[data-preco]');
    expect(semNbsp(linha.text())).toBe(
      '7 dias grátis. Depois, R$ 197,00 por mês, só com o seu OK.'
    );
    expect(linha.classes()).toEqual(
      expect.arrayContaining(['text-base', 'font-semibold'])
    );
    expect(linha.find('.i-lucide-gift').exists()).toBe(true);
  });

  it('puts the price right below the text, before what the agent needs', () => {
    const wrapper = mount(ContratadoCartao, {
      props: { modelo: UNIVERSAL, plano: plano() },
    });

    const html = wrapper.html();
    const texto = html.indexOf(t('AGENTS.CONTRATADOS.CARTAO.TEXTO'));
    const preco = html.indexOf('data-preco');
    const precisa = html.indexOf(t('AGENTS.CONTRATADOS.CARTAO.PRECISA'));
    expect(texto).toBeGreaterThan(-1);
    expect(texto).toBeLessThan(preco);
    expect(preco).toBeLessThan(precisa);
  });

  it('account in the middle of the free days: the card says how many are left', () => {
    const wrapper = mount(ContratadoCartao, {
      props: { modelo: UNIVERSAL, plano: plano({ dias_restantes: 4 }) },
    });

    const linha = wrapper.get('[data-preco]');
    expect(semNbsp(linha.text())).toBe(
      'Faltam 4 dias grátis. Depois, R$ 197,00 por mês, só com o seu OK.'
    );
    expect(linha.find('.i-lucide-gift').exists()).toBe(true);
  });

  it('account that already used the free days: only the price, with the tag icon', () => {
    const wrapper = mount(ContratadoCartao, {
      props: {
        modelo: UNIVERSAL,
        plano: plano({ situacao: 'pausado', dias_restantes: null }),
      },
    });

    const linha = wrapper.get('[data-preco]');
    expect(semNbsp(linha.text())).toBe(
      'R$ 197,00 por mês. Os dias grátis já foram usados.'
    );
    expect(linha.find('.i-lucide-tag').exists()).toBe(true);
  });

  it('without a plan, no price line', () => {
    const wrapper = mount(ContratadoCartao, { props: { modelo: UNIVERSAL } });

    expect(wrapper.find('[data-preco]').exists()).toBe(false);
  });

  it('the section passes each model its plan', () => {
    const wrapper = mount(ProntosParaContratar, {
      props: { modelos: [UNIVERSAL], planos: { [UNIVERSAL]: plano() } },
    });

    expect(semNbsp(wrapper.get('[data-preco]').text())).toBe(
      '7 dias grátis. Depois, R$ 197,00 por mês, só com o seu OK.'
    );
  });

  // #3912 PR 3: a Prospecção não tem agente. A faixa fala das buscas novas, e o que ela não troca é o de todos.
  it('Prospecção: the paused banner talks about new searches, the rest falls back to the common copy', () => {
    const opcoes = {
      nome: 'a Prospecção',
      admin: true,
      te,
      proprio: 'PROSPECCAO',
    };
    const pausada = faixaDoPlano(
      t,
      plano({ situacao: 'pausado', dias_restantes: 0 }),
      'pt_BR',
      opcoes
    );
    expect(pausada.titulo).toBe(
      'As buscas novas estão em pausa: os dias grátis acabaram'
    );
    expect(semNbsp(pausada.texto)).toBe(
      'As listas, as empresas que você achou, o envio ao funil e a exportação continuam. Toque em OK e as buscas novas voltam na hora: R$ 197,00 por mês.'
    );
    expect(pausada.cartao).toBe(false);

    const gratis = faixaDoPlano(
      t,
      plano({ dias_restantes: 3 }),
      'pt_BR',
      opcoes
    );
    expect(gratis.titulo).toBe('Faltam 3 dias grátis');
    expect(semNbsp(gratis.texto)).toBe(
      'Para as buscas novas continuarem depois, toque em OK: R$ 197,00 por mês na fatura da Hub2You. As listas e as empresas que você achou ficam.'
    );
    // Longe do fim, o OK não é o botão cheio acima do trabalho da página; no último dia e na pausa, é.
    expect(gratis.okEmContorno).toBe(true);
    expect(pausada.okEmContorno).toBe(false);
    expect(
      faixaDoPlano(t, plano({ dias_restantes: 0 }), 'pt_BR', opcoes)
        .okEmContorno
    ).toBe(false);
    expect(
      faixaDoPlano(t, plano({ aceite: { por: 'Ana' } }), 'pt_BR', opcoes)
        .pararCurto
    ).toBe(true);
    expect(
      faixaDoPlano(t, plano({ dias_restantes: 3 }), 'pt_BR').okEmContorno
    ).toBe(false);
    // Cobrança parada: o "Continuar" fica em contorno enquanto as buscas funcionam; no último dia, cheio.
    vi.useFakeTimers();
    vi.setSystemTime(new Date(2027, 0, 10, 12));
    const parou = ate =>
      faixaDoPlano(
        t,
        plano({
          situacao: 'pagando',
          dias_restantes: null,
          parada: { por: 'Ana', em: '2027-01-05T09:30:00Z', atende_ate: ate },
        }),
        'pt_BR',
        opcoes
      ).okEmContorno;
    expect(parou('2027-01-18')).toBe(true);
    expect(parou('2027-01-10')).toBe(false);
    vi.useRealTimers();

    const recado = faixaDoPlano(
      t,
      plano({ situacao: 'pausado', dias_restantes: 0 }),
      'pt_BR',
      {
        ...opcoes,
        admin: false,
      }
    ).recado;
    expect(recado).toBe(
      'Oi! As buscas novas da Prospecção estão em pausa. Para elas voltarem, é só tocar em "OK, quero continuar" na página Prospecção.'
    );
  });

  it('comProprio: without a plan of its own, the common copy as is', () => {
    expect(comProprio(t, te, '')).toBe(t);
    expect(comProprio(t, null, 'PROSPECCAO')).toBe(t);
    const dele = comProprio(t, te, 'PROSPECCAO');
    expect(
      dele('AGENTS.CONTRATADOS.PLANO.JANELA.TITULO_COBRANCA', { nome: 'x' })
    ).toBe('Cobrança da Prospecção');
    expect(
      dele('AGENTS.CONTRATADOS.PLANO.JANELA.TITULO_ACEITAR', {
        nome: 'a Prospecção',
      })
    ).toBe('Continuar com a Prospecção?');
  });

  it('comProprio: a language without its own copy takes the English one, never the common (agent) copy', () => {
    const chave = 'AGENTS.CONTRATADOS.PLANO.FAIXA.ONDE_AGENTE';
    const dele = 'AGENTS.CONTRATADOS.PLANO.FAIXA.PROSPECCAO.ONDE_AGENTE';
    const soNoIngles = (k, locale) => k === dele && locale === 'en';
    const traduz = vi.fn(k => k);

    comProprio(traduz, soNoIngles, 'PROSPECCAO')(chave);

    expect(traduz).toHaveBeenCalledWith(dele);
  });
});

// #3947 — o botão da página do modelo fala de teste só com dias grátis pela frente; os dias vêm do plano.
describe('testeGratis (#3947)', () => {
  it('offers the whole free days to whoever has not started them', () => {
    expect(testeGratis(plano())).toEqual({ comecou: false, dias: 7 });
    expect(testeGratis(plano({ dias_gratis: 14, dias_restantes: 14 }))).toEqual(
      { comecou: false, dias: 14 }
    );
    expect(t('AGENTS.CONTRATADOS.TESTAR.BOTAO', { dias: 7 }, 7)).toBe(
      'Testar grátis por 7 dias'
    );
  });

  it('counts only the days left once they started: hiring again does not restart them', () => {
    expect(testeGratis(plano({ dias_restantes: 3 }))).toEqual({
      comecou: true,
      dias: 3,
    });
    expect(testeGratis(plano({ dias_restantes: 0 }))).toEqual({
      comecou: true,
      dias: 0,
    });
    expect(
      t('AGENTS.CONTRATADOS.TESTAR.BOTAO_JA_COMECOU', { dias: 1 }, 1)
    ).toBe('Testar grátis por mais 1 dia');
  });

  it.each([
    ['paused', { situacao: 'pausado', dias_restantes: null }],
    ['paying', { situacao: 'pagando', dias_restantes: null }],
    ['released', { situacao: 'liberado', dias_restantes: null }],
    ['no free days', { dias_gratis: 0, dias_restantes: 0 }],
  ])('is off when %s', (_caso, extra) => {
    expect(testeGratis(plano(extra))).toBeNull();
  });

  it('is off without a plan', () => {
    expect(testeGratis(null)).toBeNull();
    expect(notaAntesDeCriar(t, null)).toBe('');
  });
});

describe('notaAntesDeCriar (#3947)', () => {
  it('says that nothing is charged without the OK, and when the days start', () => {
    expect(notaAntesDeCriar(t, plano())).toBe(
      'Nada é cobrado agora. Os 7 dias grátis começam hoje. Depois, sem o seu OK, o agente para de atender e nada é cobrado.'
    );
    expect(notaAntesDeCriar(t, plano({ dias_restantes: 3 }))).toContain(
      'Faltam 3 dias grátis. Depois, sem o seu OK, o agente para de atender'
    );
    expect(notaAntesDeCriar(t, plano({ dias_restantes: 0 }))).toContain(
      'à meia-noite, sem o seu OK, o agente para de atender.'
    );
    expect(
      notaAntesDeCriar(t, plano({ situacao: 'pausado', dias_restantes: null }))
    ).toContain('só atende depois que você tocar em "OK, quero continuar"');
  });

  it('is empty for whoever gave the OK, pays or is released', () => {
    const aceite = { por: 'Ana', em: '2026-12-12T01:30:00Z' };
    expect(notaAntesDeCriar(t, plano({ aceite }))).toBe('');
    expect(notaAntesDeCriar(t, plano({ aceite, dias_restantes: 3 }))).toBe('');
    expect(notaAntesDeCriar(t, plano({ situacao: 'pagando' }))).toBe('');
    expect(notaAntesDeCriar(t, plano({ situacao: 'liberado' }))).toBe('');
  });

  it('drops "only with your OK" from the price line once the OK was given', () => {
    const aceite = { por: 'Ana', em: '2026-12-12T01:30:00Z' };
    [7, 3, 0].forEach(dias => {
      expect(
        linhaDoPreco(t, plano({ dias_restantes: dias }), 'pt_BR')
      ).toContain('só com o seu OK');
      expect(
        linhaDoPreco(t, plano({ aceite, dias_restantes: dias }), 'pt_BR')
      ).not.toContain('OK');
    });
  });
});
