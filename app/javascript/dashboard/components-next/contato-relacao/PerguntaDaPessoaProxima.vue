<script setup>
// #4009 — "Ana é uma pessoa próxima de você?", no topo da conversa do Instagram. Quem decide se há pergunta é o servidor
// (Crm::Relacao::Pergunta): a conta segue a pessoa, a equipe já falou com ela, ninguém respondeu e a IA atende ali. Só o
// administrador recebe a pergunta: é sobre quem é próximo do dono, e o "Não" de outra pessoa a calaria para ele.
//
// Sim marca; Não também é resposta, e a pergunta não volta; × "Agora não" some só para quem tocou, sem gravar. Depois de
// responder, "Desfazer" volta ao que era, inclusive a pergunta. Falha em ler não aparece: a pergunta fica para a próxima.
//
// Quem monta (MessagesView) usa a conversa como key: outra conversa começa do zero.
import { computed, nextTick, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useElementSize } from '@vueuse/core';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { emitter } from 'shared/helpers/mitt';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  RELACAO,
  RELACAO_MUDOU,
  chaveDoTexto,
  ler,
  marcaDoContato,
} from './relacaoDoContato';
import { deixadaParaDepois, deixarParaDepois } from './agoraNao';
import { primeiroNomeDoContato } from './primeiroNome';
import { iaLivre, temAgente } from './quemAtende';
import { useGravarRelacao } from './useGravarRelacao';

const props = defineProps({
  contactId: { type: [Number, String], default: null },
  conversa: { type: Object, default: null },
});
// A faixa entrou na tela ou saiu dela: o aviso acima abre espaço.
const emit = defineEmits(['aparece']);

const { t } = useI18n();
const { isAdmin } = useAdmin();
const contatoPorId = useMapGetter('contacts/getContact');
const usuario = useMapGetter('getCurrentUser');
const eu = useId();
const gravar = useGravarRelacao(eu);

const ESTADO = { PERGUNTA: 'pergunta', SIM: 'sim', NAO: 'nao' };
const estado = ref(null);
watch(estado, novo => emit('aparece', Boolean(novo)), { immediate: true });
// A resposta a caminho (ESTADO.SIM ou ESTADO.NAO) ou 'desfazer'; vazio: nada a caminho.
const salvando = ref('');
const falhou = ref(false);
// As caixas em que um agente responde esta pessoa: nas outras, a faixa não promete a IA.
const caixasComAgente = ref([]);

const raiz = ref(null);
// Uma linha só quando a faixa tem espaço: o painel do contato aberto estreita a coluna, e a largura da janela não diz isso.
const LARGURA_DE_UMA_LINHA = 720;
const { width } = useElementSize(raiz);
const larga = computed(() => width.value >= LARGURA_DE_UMA_LINHA);
// Computador pequeno com o painel aberto: os dois botões lado a lado cortariam o texto.
const LARGURA_DE_DOIS_BOTOES = 240;
const empilhada = computed(() => width.value < LARGURA_DE_DOIS_BOTOES);
const larguraDaResposta = computed(() => {
  if (larga.value) return 'min-w-36';
  return empilhada.value ? 'w-full' : 'flex-1 !px-1.5';
});
const contato = computed(() => contatoPorId.value(props.contactId));
const nome = computed(() => primeiroNomeDoContato(contato.value));
const marca = computed(() => marcaDoContato(contato.value));
const perguntando = computed(() => estado.value === ESTADO.PERGUNTA);

// Só a última leitura vale, e nenhuma vale depois que a pessoa respondeu.
let leitura = 0;
const perguntar = async () => {
  leitura += 1;
  const minha = leitura;
  const antes = marca.value;
  let resposta = null;
  try {
    resposta = await ler(props.contactId);
  } catch {
    // Sem acesso ou sem rede: sem pergunta. A que estava na tela pode já ter sido respondida por outra pessoa.
    if (minha === leitura) estado.value = null;
    return;
  }
  if (minha !== leitura) return;
  // Alguém marcou (ou o contato só chegou à tela agora, talvez já marcado) enquanto a resposta vinha: ela já não vale.
  if (marca.value !== antes) {
    perguntar();
    return;
  }
  caixasComAgente.value = resposta.caixasComAgente;
  estado.value = resposta.perguntar ? ESTADO.PERGUNTA : null;
  // Com a pergunta de pé, o aviso de que não salvou fica: a pessoa ainda não respondeu.
  if (!resposta.perguntar) falhou.value = false;
};

const focar = seletor =>
  nextTick(() =>
    (seletor ? raiz.value?.querySelector(seletor) : raiz.value)?.focus({
      preventScroll: true,
    })
  );

const RELACAO_DA_RESPOSTA = {
  [ESTADO.SIM]: RELACAO.PROXIMA,
  [ESTADO.NAO]: RELACAO.INTERESSADO,
};
// Os botões da pergunta e o "Desfazer" trocam de lugar sob o dedo: o segundo toque de quem toca duas vezes não vale.
const TOQUE_REPETIDO_MS = 1000;
let trocouEm = 0;
// Quando a resposta dada aqui foi gravada: o "Desfazer" só vale sobre ela.
let respondidoEm = null;
const toqueRepetido = () => Date.now() - trocouEm < TOQUE_REPETIDO_MS;
const mostrar = novo => {
  estado.value = novo;
  trocouEm = Date.now();
  focar();
};
const fechar = () => {
  estado.value = null;
  falhou.value = false;
};
const fuiEu = ({ marcadaPor }) => marcadaPor?.id === usuario.value?.id;
// `agora`: o que vale no servidor. Sem ele, ou sem quem marcou (saiu da conta), o aviso não diz quem foi.
const avisarJaRespondida = agora => {
  fechar();
  if (!agora?.marcadaPor) {
    useAlert(t('PESSOA_PROXIMA.PERGUNTA.JA_RESPONDIDA', { nome: nome.value }));
    return;
  }
  useAlert(
    t(`PESSOA_PROXIMA.PERGUNTA.JA_MARCOU.${fuiEu(agora) ? 'VOCE' : 'COLEGA'}`, {
      quem: agora.marcadaPor.name,
      nome: nome.value,
      relacao: t(chaveDoTexto(agora.relacao, 'ROTULO')),
    })
  );
};
const responder = async resposta => {
  if (toqueRepetido()) return;
  leitura += 1;
  salvando.value = resposta;
  falhou.value = false;
  try {
    // A pergunta só existe enquanto ninguém marcou: a resposta que chega depois de outra não passa por cima dela.
    const { marcadaEm, recusada } = await gravar(
      props.contactId,
      RELACAO_DA_RESPOSTA[resposta],
      { marcaVista: null }
    );
    if (recusada) {
      const agora = await ler(props.contactId);
      // A gravação que chegou sem a resposta voltar é recusada na segunda vez: quem marcou foi a própria pessoa, e está pronto.
      if (agora.relacao !== RELACAO_DA_RESPOSTA[resposta] || !fuiEu(agora)) {
        avisarJaRespondida(agora);
        return;
      }
    }
    respondidoEm = marcadaEm;
    mostrar(resposta);
  } catch {
    falhou.value = true;
    focar(`[data-resposta="${resposta}"]`);
  } finally {
    salvando.value = '';
  }
};
const desfazer = async () => {
  if (toqueRepetido()) return;
  leitura += 1;
  salvando.value = 'desfazer';
  try {
    const {
      perguntar: aindaVale,
      marcadaEm,
      recusada,
    } = await gravar(props.contactId, RELACAO.INTERESSADO, {
      desfazer: true,
      marcaVista: respondidoEm,
    });
    falhou.value = false;
    // Já há outra marca, e nada foi desfeito: a faixa não some calada. Sem marca, a resposta já tinha sido desfeita em outra aba.
    if (recusada && marcadaEm) {
      avisarJaRespondida(await ler(props.contactId).catch(() => null));
      return;
    }
    // Outra pessoa marcou nesse meio-tempo, ou a conta deixou de seguir a pessoa: a pergunta já não vale, e a faixa sai.
    mostrar(aindaVale ? ESTADO.PERGUNTA : null);
  } catch {
    falhou.value = true;
    focar('[data-desfazer]');
  } finally {
    salvando.value = '';
  }
};

const agoraNao = () => {
  leitura += 1;
  deixarParaDepois(props.contactId);
  fechar();
};

const lerSePuder = () => {
  const { contactId } = props;
  if (contactId && isAdmin.value && !deixadaParaDepois(contactId)) perguntar();
};
watch(() => [props.contactId, isAdmin.value], lerSePuder, { immediate: true });

// Outra pessoa respondeu, ou a relação mudou no painel: a pergunta (ou a confirmação) que já não vale sai.
// O "Desfazer" só vale sobre a resposta dada aqui, nunca sobre a marca que outra pessoa pôs depois. Dois podem responder
// o mesmo ao mesmo tempo, ou a mesma pessoa marcar de novo em outra aba: por isso confere também quem marcou e quando.
const conferirResposta = async () => {
  if (contato.value?.relacao !== RELACAO_DA_RESPOSTA[estado.value]) {
    fechar();
    return;
  }
  leitura += 1;
  const minha = leitura;
  try {
    const resposta = await ler(props.contactId);
    if (minha !== leitura) return;
    caixasComAgente.value = resposta.caixasComAgente;
    if (
      resposta.marcadaPor?.id !== usuario.value?.id ||
      resposta.marcadaEm !== respondidoEm
    )
      fechar();
  } catch {
    // Sem rede: a confirmação fica como está.
  }
};
// A pergunta some enquanto é conferida: tocar nela agora passaria por cima da marca que acabou de chegar.
const conferirPergunta = () => {
  estado.value = null;
  lerSePuder();
};
const respondido = () =>
  contato.value?.relacao !== RELACAO.INTERESSADO ||
  Boolean(contato.value.relacao_marcada_em);
// Mudou durante a gravação: confere quando ela termina.
let mudouAoSalvar = false;
const conferir = () => {
  if (salvando.value) {
    mudouAoSalvar = true;
    return;
  }
  if (perguntando.value) {
    // Sem marca nenhuma (acabou de desfazer, por exemplo), a pergunta continua valendo.
    if (respondido()) conferirPergunta();
  } else if (estado.value) conferirResposta();
};
watch(marca, (_nova, antes) => {
  // Outra pessoa respondeu e desfez: ninguém respondeu ainda, e a pergunta pode voltar.
  if (!estado.value && antes && !respondido()) lerSePuder();
  else conferir();
});
watch(salvando, agora => {
  if (agora || !mudouAoSalvar) return;
  mudouAoSalvar = false;
  conferir();
});
const aoMudarFora = ({ contactId, origem }) => {
  if (origem === eu || contactId !== props.contactId) return;
  // Também com a primeira leitura a caminho: a resposta dela já nasceu velha.
  if (estado.value && !perguntando.value) fechar();
  else if (salvando.value) mudouAoSalvar = true;
  else conferirPergunta();
};
emitter.on(RELACAO_MUDOU, aoMudarFora);
onBeforeUnmount(() => {
  emitter.off(RELACAO_MUDOU, aoMudarFora);
  emit('aparece', false);
});

const titulo = computed(() => {
  if (perguntando.value) {
    return t('PESSOA_PROXIMA.PERGUNTA.TITULO', { nome: nome.value });
  }
  if (falhou.value) return t('PESSOA_PROXIMA.PRONTO.NAO_DESFEZ');
  return estado.value === ESTADO.SIM
    ? t('PESSOA_PROXIMA.PRONTO.SIM.TITULO', { nome: nome.value })
    : t('PESSOA_PROXIMA.PRONTO.NAO.TITULO', { nome: nome.value });
});
// Só com a IA atendendo há o que dizer dela. Com a conversa na mão da equipe, ou sem agente, o título basta; na falha do "Desfazer", a
// frase diz o que continua valendo.
const comAgente = computed(() =>
  temAgente(caixasComAgente.value, props.conversa)
);
const iaAtende = computed(() => comAgente.value && iaLivre(props.conversa));
const apoio = computed(() => {
  if (perguntando.value)
    return comAgente.value
      ? t('PESSOA_PROXIMA.PERGUNTA.APOIO')
      : t('PESSOA_PROXIMA.PERGUNTA.APOIO_SEM_AGENTE');
  const resposta = estado.value === ESTADO.SIM ? 'SIM' : 'NAO';
  if (falhou.value)
    return t(`PESSOA_PROXIMA.PRONTO.${resposta}.AINDA`, { nome: nome.value });
  return iaAtende.value ? t(`PESSOA_PROXIMA.PRONTO.${resposta}.APOIO`) : '';
});
const respostas = computed(() => [
  {
    id: ESTADO.SIM,
    texto: t('PESSOA_PROXIMA.PERGUNTA.SIM'),
    variante: 'solid',
  },
  {
    id: ESTADO.NAO,
    texto: t('PESSOA_PROXIMA.PERGUNTA.NAO'),
    variante: 'outline',
  },
]);
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <section
    v-if="estado"
    ref="raiz"
    tabindex="-1"
    :aria-label="titulo"
    :data-estado="estado"
    data-pergunta-da-pessoa-proxima
    class="relative my-4 me-16 ms-4 flex flex-wrap rounded-xl border border-n-weak bg-n-solid-2 p-4 text-sm text-n-slate-12 focus:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
    :class="[
      perguntando ? 'gap-4' : 'gap-x-3 gap-y-1',
      larga || perguntando ? 'items-center' : 'items-start',
    ]"
    :data-larga="larga"
  >
    <span
      v-if="!perguntando"
      class="-my-1 grid size-8 shrink-0 place-items-center rounded-full"
      :class="
        falhou ? 'bg-n-ruby-3 text-n-ruby-11' : 'bg-n-teal-3 text-n-teal-11'
      "
      aria-hidden="true"
    >
      <span
        class="size-4"
        :class="falhou ? 'i-lucide-circle-alert' : 'i-lucide-check'"
      />
    </span>
    <div class="min-w-0 flex-1" :class="perguntando && !larga && 'basis-full'">
      <p
        class="m-0 text-balance text-base font-semibold leading-6"
        :class="!larga && 'pe-9'"
      >
        {{ titulo }}
      </p>
      <p
        v-if="apoio"
        class="m-0 mt-2 text-pretty leading-5 text-n-slate-11"
        data-apoio
      >
        {{ apoio }}
      </p>
    </div>
    <div
      v-if="!perguntando"
      :class="larga ? 'shrink-0' : 'order-last -mb-3 ms-11 basis-full'"
    >
      <Button
        type="button"
        variant="link"
        data-desfazer
        class="min-h-11"
        :icon="falhou ? 'i-lucide-refresh-cw' : 'i-lucide-undo-2'"
        :label="
          falhou
            ? t('PESSOA_PROXIMA.PRONTO.TENTAR_DE_NOVO')
            : t('PESSOA_PROXIMA.PRONTO.DESFAZER')
        "
        :is-loading="salvando === 'desfazer'"
        :disabled="Boolean(salvando)"
        @click="desfazer"
      />
    </div>
    <div
      v-if="perguntando"
      class="flex gap-3"
      :class="[larga ? 'shrink-0' : 'w-full max-w-sm', empilhada && 'flex-col']"
    >
      <Button
        v-for="resposta in respostas"
        :key="resposta.id"
        type="button"
        :variant="resposta.variante"
        :color="resposta.variante === 'solid' ? 'blue' : 'slate'"
        :data-resposta="resposta.id"
        class="!min-h-11 !rounded-xl"
        :class="[
          larguraDaResposta,
          salvando === resposta.id && 'disabled:!opacity-100',
        ]"
        :label="
          salvando === resposta.id
            ? t('PESSOA_PROXIMA.PERGUNTA.SALVANDO')
            : resposta.texto
        "
        :is-loading="salvando === resposta.id"
        :disabled="Boolean(salvando)"
        @click="responder(resposta.id)"
      />
    </div>
    <Button
      type="button"
      variant="ghost"
      color="slate"
      icon="i-lucide-x"
      class="!size-11 shrink-0"
      :class="larga ? '-mx-2' : 'absolute end-0.5 top-1.5'"
      :title="
        perguntando
          ? t('PESSOA_PROXIMA.PERGUNTA.AGORA_NAO')
          : t('PESSOA_PROXIMA.PRONTO.FECHAR')
      "
      :aria-label="
        perguntando
          ? t('PESSOA_PROXIMA.PERGUNTA.AGORA_NAO')
          : t('PESSOA_PROXIMA.PRONTO.FECHAR')
      "
      :disabled="Boolean(salvando)"
      data-fechar
      @click="perguntando ? agoraNao() : fechar()"
    />
    <p
      v-if="perguntando && falhou"
      role="alert"
      class="m-0 flex basis-full items-start gap-2 font-medium leading-5 text-n-ruby-11"
      data-erro
    >
      <span
        class="i-lucide-circle-alert mt-0.5 size-4 shrink-0"
        aria-hidden="true"
      />
      {{ t('PESSOA_PROXIMA.PERGUNTA.ERRO') }}
    </p>
  </section>
</template>
