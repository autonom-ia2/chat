import { avisoDoEmail, contaDoLogin, diasAte } from '../avisoDoEmail';
import { ESTADOS } from '../../canais/estadoDoCanal';
import { traduzir } from '../../canais/conectar/email/specs/apoioDoEmail';

// #3793 PR 7 — o cartão do topo da caixa de e-mail: um caminho só por motivo, para quem muda e para quem só vê.

const HOJE = new Date(2026, 11, 13, 10, 0);
const google = extra => ({
  id: 9,
  channel_type: 'Channel::Email',
  provider: 'google',
  email: 'contato@loja.com.br',
  ...extra,
});
const microsoft = extra => google({ provider: 'microsoft', ...extra });
const senha = extra =>
  google({ provider: null, imap_address: 'imap.loja.com.br', ...extra });

const aviso = (caixa, pode = true) =>
  avisoDoEmail({ caixa, pode, hoje: HOJE, idioma: 'pt-BR', t: traduzir });

describe('avisoDoEmail', () => {
  it('não diz nada da caixa que funciona', () => {
    expect(aviso(google())).toBeNull();
    expect(aviso(senha())).toBeNull();
  });

  it('pede para entrar de novo quando o login perdeu a validade (q2), com o provedor certo', () => {
    const doGoogle = aviso(
      google({
        reauthorization_required: true,
        email_motivo_da_queda: 'acesso_revogado',
      })
    );
    expect(doGoogle).toMatchObject({
      estado: ESTADOS.PEDE_LOGIN,
      tom: 'vermelho',
      acao: 'entrar',
      titulo: 'O Google pediu para entrar de novo',
      rotulo: 'Entrar com o Google',
    });
    expect(doGoogle.texto).toContain('estão guardados no Google');
    // Sem motivo (o contador de falhas), o caminho é o mesmo.
    expect(aviso(microsoft({ reauthorization_required: true }))).toMatchObject({
      titulo: 'A Microsoft pediu para entrar de novo',
      acao: 'entrar',
    });
  });

  it('leva a chave recusada à renovação, nunca a entrar de novo (q9, r1)', () => {
    const recusada = aviso(
      google({
        reauthorization_required: true,
        email_motivo_da_queda: 'chave_recusada',
      })
    );
    expect(recusada).toMatchObject({
      estado: ESTADOS.EMAIL_PARADO,
      acao: 'renovar',
      titulo: 'O Google não aceita mais a chave deste e-mail',
      rotulo: 'Renovar a chave',
    });
    const venceu = aviso(
      microsoft({
        reauthorization_required: true,
        email_motivo_da_queda: 'chave_recusada',
        email_chave_vence_em: '2026-10-30',
      })
    );
    expect(venceu.titulo).toBe('A chave da Microsoft venceu em 30/10');
  });

  it('leva a senha recusada e o servidor recusado ao campo certo', () => {
    expect(
      aviso(senha({ email_motivo_da_queda: 'login_recusado' }))
    ).toMatchObject({
      estado: ESTADOS.EMAIL_PARADO,
      aba: 'configuration',
      campo: 'senha',
      rotulo: 'Colocar a senha nova',
    });
    expect(
      aviso(senha({ email_motivo_da_queda: 'servidor_recusado' }))
    ).toMatchObject({
      campo: 'servidor',
      rotulo: 'Corrigir o servidor',
      titulo: 'Os e-mails pararam',
    });
  });

  // #3715: os e-mails chegam, mas a senha de envio foi recusada.
  it('leva à senha de envio quando só as respostas não saem', () => {
    const naoSai = aviso(senha({ email_motivo_da_queda: 'envio_recusado' }));
    expect(naoSai).toMatchObject({
      estado: ESTADOS.EMAIL_NAO_SAI,
      campo: 'senha_de_envio',
      aba: 'configuration',
      rotulo: 'Colocar a senha de envio',
      titulo: 'As respostas não estão saindo',
      suporte: 'EMAIL_ENVIO',
    });
    expect(naoSai.texto).toContain('continuam chegando');
    expect(
      aviso(senha({ email_motivo_da_queda: 'envio_recusado' }), false)
    ).toMatchObject({ rotulo: '', semPermissao: true });
  });

  it('diz o mesmo fato a quem só vê, sem botão, e marca para o cartão dizer a quem pedir', () => {
    const soVe = aviso(
      microsoft({
        reauthorization_required: true,
        email_motivo_da_queda: 'chave_recusada',
      }),
      false
    );
    expect(soVe.rotulo).toBe('');
    expect(soVe.semPermissao).toBe(true);
    expect(soVe.texto).toContain('Quando alguém renovar a chave');
    expect(
      aviso(senha({ email_motivo_da_queda: 'login_recusado' }), false)
    ).toMatchObject({ rotulo: '', semPermissao: true });
  });

  it('mostra a instabilidade de 15 minutos em âmbar, sem botão (q1)', () => {
    const ha = minutos =>
      new Date(HOJE.getTime() - minutos * 60 * 1000).toISOString();
    expect(aviso(google({ email_instavel_desde: ha(14) }))).toBeNull();
    const instavel = aviso(google({ email_instavel_desde: ha(20) }));
    expect(instavel).toMatchObject({
      estado: ESTADOS.EMAIL_INSTAVEL,
      tom: 'ambar',
      titulo: 'O Google está demorando para responder',
    });
    expect(instavel.rotulo).toBeUndefined();
    expect(aviso(senha({ email_instavel_desde: ha(15) })).titulo).toBe(
      'O servidor de e-mail está demorando para responder'
    );
    expect(instavel.texto).toMatch(/^Desde as /);
    expect(instavel.suporte).toBeUndefined();
  });

  it('passadas 2 horas, traz o suporte e, na caixa de senha, o endereço (q1)', () => {
    const ha = minutos =>
      new Date(HOJE.getTime() - minutos * 60 * 1000).toISOString();
    const doGoogle = aviso(google({ email_instavel_desde: ha(130) }));
    // Passadas 2 horas, o selo deixa de dizer que reconecta sozinho: o cartão pede algo.
    expect(doGoogle).toMatchObject({
      estado: ESTADOS.EMAIL_DEMORANDO,
      suporte: 'EMAIL_INSTAVEL',
    });
    expect(doGoogle.rotulo).toBeUndefined();
    expect(aviso(senha({ email_instavel_desde: ha(130) }))).toMatchObject({
      suporte: 'EMAIL_INSTAVEL',
      rotulo: 'Conferir o servidor',
      aba: 'configuration',
      campo: 'servidor',
    });
    const ontem = new Date(HOJE);
    ontem.setDate(ontem.getDate() - 1);
    expect(
      aviso(google({ email_instavel_desde: ontem.toISOString() })).texto
    ).toMatch(/^Desde ontem, às /);
    expect(
      aviso(google({ email_instavel_desde: ha(3 * 24 * 60) })).texto
    ).toMatch(/^Desde 10\/12, às /);
    expect(
      aviso(google({ email_instavel_desde: ha(20 * 24 * 60) })).texto
    ).toMatch(/^Desde 23\/11, às /);
    expect(
      aviso(
        google({
          email_instavel_desde: new Date(2025, 11, 20, 9, 0).toISOString(),
        })
      ).texto
    ).toMatch(/^Desde 20\/12\/2025, às /);
  });

  it('avisa a chave da Microsoft que vence nos próximos 30 dias (q8, q8v)', () => {
    expect(aviso(microsoft({ email_chave_vence_em: '2027-02-01' }))).toBeNull();
    expect(
      aviso(microsoft({ email_chave_vence_em: '2026-12-24' }))
    ).toMatchObject({
      estado: ESTADOS.CHAVE_VENCE,
      tom: 'ambar',
      titulo: 'A chave da Microsoft vence em 24/12',
      acao: 'renovar',
      rotulo: 'Renovar a chave',
    });
    expect(
      aviso(microsoft({ email_chave_vence_em: '2026-12-24' }), false)
    ).toMatchObject({ rotulo: '', semPermissao: true });
    expect(
      aviso(
        microsoft({
          email_chave_vence_em: '2026-12-24',
          email_chave_vence_estimado: true,
        })
      ).titulo
    ).toBe('A chave da Microsoft pode vencer perto de 24/12');
    // Venceu e a caixa ainda não leu de novo: o título já diz.
    expect(
      aviso(microsoft({ email_chave_vence_em: '2026-12-12' })).titulo
    ).toBe('A chave da Microsoft venceu em 12/12');
  });

  it('conta os dias no calendário de quem olha', () => {
    expect(diasAte('2026-12-13', HOJE)).toBe(0);
    expect(diasAte('2027-01-12', HOJE)).toBe(30);
    expect(diasAte('', HOJE)).toBeNull();
  });

  // #3794: a conta com que se entra de novo é a mesma do botão de reautorizar.
  it('diz a conta do login no Google com IMAP, e o endereço nos outros', () => {
    const login = { imap_enabled: true, imap_login: 'eu@loja.com.br' };
    expect(contaDoLogin(google(login))).toBe('eu@loja.com.br');
    expect(contaDoLogin(microsoft(login))).toBe('contato@loja.com.br');
    expect(contaDoLogin(google())).toBe('contato@loja.com.br');
  });
});
