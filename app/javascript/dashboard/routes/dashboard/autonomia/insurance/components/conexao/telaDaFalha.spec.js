import { describe, it, expect } from 'vitest';
import {
  PRAZO_DA_SESSAO_MS,
  PRAZO_DO_SUPORTE_MS,
  passouDoPrazo,
  telaDaFalha,
  venceEm,
} from './telaDaFalha';

// #3703 PR 3 e 5 — o despacho das falhas da aba Conexão. Nenhum estado com falha devolve `null` (que, em `telaPara`,
// cairia na aba antiga): cada um tem a sua tela.
const AGORA = new Date('2026-12-12T12:00:00Z').getTime();
const HORA = 60 * 60 * 1000;
const haHoras = h => new Date(AGORA - h * HORA).toISOString();

const conexao = (extra = {}) => ({
  status: 'ready',
  failure: null,
  last_capability_scan_at: '2026-12-01T10:35:00Z',
  fora_desde: null,
  ...extra,
});

const tela = (c, { podeGerenciar = true, podeConectar = true } = {}) =>
  telaDaFalha({ conexao: c, podeGerenciar, podeConectar, agora: AGORA });

describe('telaDaFalha', () => {
  it('pronta e de passagem sem falha não são falha', () => {
    expect(tela(conexao())).toBeNull();
    expect(tela(conexao({ status: 'discovering' }))).toBeNull();
  });

  it('sem conexão: quem só vê pede a quem cuida; sem cofre, o suporte; quem pode, a primeira vez', () => {
    const nada = conexao({ status: 'not_configured' });
    expect(tela(nada, { podeGerenciar: false, podeConectar: false })).toBe(
      'so_ve_primeira'
    );
    expect(tela(nada, { podeConectar: false })).toBe('sem_cofre');
    expect(tela(nada)).toBeNull();
  });

  it('tentando de novo com a falha antiga: as etapas, não a falha velha', () => {
    const c = conexao({
      status: 'authenticating',
      failure: { cause: 'sessions_full', actor: 'broker' },
    });
    expect(tela(c)).toBe('conectando');
  });

  it('senha recusada: quem só vê manda o recado; quem cuida sem cofre, o suporte', () => {
    const c = conexao({
      status: 'auth_required',
      failure: { cause: 'credential_rejected', actor: 'broker' },
    });
    expect(tela(c, { podeGerenciar: false, podeConectar: false })).toBe(
      'senha_so_ve'
    );
    expect(tela(c, { podeConectar: false })).toBe('sem_cofre');
  });

  it('a causa decide antes do status: vagas ocupadas, mesmo com o ator da corretora', () => {
    const c = conexao({
      status: 'auth_required',
      failure: { cause: 'sessions_full', actor: 'broker' },
    });
    expect(tela(c)).toBe('vagas');
    expect(tela(c, { podeGerenciar: false, podeConectar: false })).toBe(
      'vagas'
    );
  });

  it('Aggilizador fora: na primeira leitura, a espera; depois, "volta sozinha" e, passadas 2 horas, o suporte', () => {
    const fora = extra =>
      conexao({
        status: 'offline',
        failure: { cause: 'portal_unavailable', actor: 'nobody' },
        ...extra,
      });
    expect(tela(fora({ last_capability_scan_at: null }))).toBe('primeira_fora');
    expect(tela(fora({ fora_desde: haHoras(1) }))).toBe('agger_fora');
    expect(tela(fora({ fora_desde: haHoras(3) }))).toBe('demorando');
    // Sem a data, não há prazo: a tela não inventa que demorou.
    expect(tela(fora())).toBe('agger_fora');
    // Fora sem causa registrada também é o Aggilizador fora.
    expect(tela(conexao({ status: 'offline' }))).toBe('agger_fora');
    expect(
      tela(
        conexao({
          status: 'offline',
          failure: { cause: 'portal_timeout', actor: 'nobody' },
        })
      )
    ).toBe('agger_fora');
  });

  it('a sessão caiu: entrando de novo sozinha até 90 minutos; depois, o suporte', () => {
    const caiu = desde =>
      conexao({
        status: 'degraded',
        failure: { cause: 'session_lost', actor: 'nobody' },
        fora_desde: desde,
      });
    expect(tela(caiu(haHoras(1)))).toBe('sessao_caiu');
    expect(tela(caiu(haHoras(2)))).toBe('sessao_caiu_passou');
  });

  it('a causa é nossa, ou o servidor pede uma pessoa: o suporte', () => {
    expect(
      tela(
        conexao({
          status: 'degraded',
          failure: { cause: 'integration_outdated', actor: 'autonomia' },
        })
      )
    ).toBe('conserto_nosso');
    expect(tela(conexao({ status: 'human_required' }))).toBe('conserto_nosso');
  });

  it('recusou sem dizer o motivo: digitar o acesso de novo; sem cofre, o suporte', () => {
    const c = conexao({ status: 'auth_required' });
    expect(tela(c)).toBe('recusado_sem_motivo');
    expect(tela(c, { podeGerenciar: false, podeConectar: false })).toBe(
      'recusado_sem_motivo'
    );
    expect(tela(c, { podeConectar: false })).toBe('sem_cofre');
  });

  it('qualquer outra falha: algo travou, nunca a aba antiga', () => {
    expect(tela(conexao({ status: 'degraded' }))).toBe('algo_travou');
    expect(
      tela(
        conexao({
          status: 'ready',
          failure: { cause: 'nova', actor: 'nobody' },
        })
      )
    ).toBe('algo_travou');
  });
});

describe('prazos', () => {
  it('contam de fora_desde; sem a data, não há prazo', () => {
    expect(venceEm(haHoras(1), PRAZO_DO_SUPORTE_MS)).toBe(AGORA + HORA);
    expect(venceEm(null, PRAZO_DO_SUPORTE_MS)).toBeNull();
    expect(venceEm('não é data', PRAZO_DO_SUPORTE_MS)).toBeNull();
    expect(passouDoPrazo(haHoras(1.5), PRAZO_DA_SESSAO_MS, AGORA)).toBe(true);
    expect(passouDoPrazo(haHoras(1), PRAZO_DA_SESSAO_MS, AGORA)).toBe(false);
    expect(passouDoPrazo(null, PRAZO_DA_SESSAO_MS, AGORA)).toBe(false);
  });
});
