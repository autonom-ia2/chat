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
import { useMapGetter } from 'dashboard/composables/store';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { emitter } from 'shared/helpers/mitt';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  RELACAO,
  RELACAO_MUDOU,
  ler,
  marcaDoContato,
} from './relacaoDoContato';
import { deixadaParaDepois, deixarParaDepois } from './agoraNao';
import { primeiroNomeDoContato } from './primeiroNome';
import { quandoAIaNaoAtende } from './quandoAIaNaoAtende';
import { useGravarRelacao } from './useGravarRelacao';

const props = defineProps({
  contactId: { type: [Number, String], default: null },
  conversa: { type: Object, default: null },
});

const { t } = useI18n();
const { isAdmin } = useAdmin();
const contatoPorId = useMapGetter('contacts/getContact');
const usuario = useMapGetter('getCurrentUser');
const eu = useId();
const gravar = useGravarRelacao(eu);

const ESTADO = { PERGUNTA: 'pergunta', SIM: 'sim', NAO: 'nao' };
const estado = ref(null);
// A resposta a caminho (ESTADO.SIM ou ESTADO.NAO) ou 'desfazer'; vazio: nada a caminho.
const salvando = ref('');
const falhou = ref(false);

const raiz = ref(null);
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
const responder = async resposta => {
  leitura += 1;
  salvando.value = resposta;
  falhou.value = false;
  try {
    await gravar(props.contactId, RELACAO_DA_RESPOSTA[resposta]);
    estado.value = resposta;
    focar();
  } catch {
    falhou.value = true;
    focar(`[data-resposta="${resposta}"]`);
  } finally {
    salvando.value = '';
  }
};
const desfazer = async () => {
  leitura += 1;
  salvando.value = 'desfazer';
  try {
    const { desfeito } = await gravar(props.contactId, RELACAO.INTERESSADO, {
      desfazer: true,
    });
    falhou.value = false;
    // Outra pessoa marcou nesse meio-tempo: vale a marca dela, e não há mais o que desfazer aqui.
    estado.value = desfeito ? ESTADO.PERGUNTA : null;
    focar();
  } catch {
    falhou.value = true;
    focar('[data-desfazer]');
  } finally {
    salvando.value = '';
  }
};

const fechar = () => {
  estado.value = null;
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
// o mesmo ao mesmo tempo: por isso confere também quem marcou.
const conferirResposta = async () => {
  if (contato.value?.relacao !== RELACAO_DA_RESPOSTA[estado.value]) {
    fechar();
    return;
  }
  leitura += 1;
  const minha = leitura;
  try {
    const { marcadaPor } = await ler(props.contactId);
    if (minha === leitura && marcadaPor?.id !== usuario.value?.id) fechar();
  } catch {
    // Sem rede: a confirmação fica como está.
  }
};
// A pergunta some enquanto é conferida: tocar nela agora passaria por cima da marca que acabou de chegar.
const conferirPergunta = () => {
  estado.value = null;
  lerSePuder();
};
// Mudou durante a gravação: confere quando ela termina.
let mudouAoSalvar = false;
const conferir = () => {
  if (salvando.value) {
    mudouAoSalvar = true;
    return;
  }
  if (perguntando.value) conferirPergunta();
  else if (estado.value) conferirResposta();
};
watch(marca, conferir);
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
onBeforeUnmount(() => emitter.off(RELACAO_MUDOU, aoMudarFora));

const titulo = computed(() => {
  if (perguntando.value) {
    return t('PESSOA_PROXIMA.PERGUNTA.TITULO', { nome: nome.value });
  }
  if (falhou.value) return t('PESSOA_PROXIMA.PRONTO.NAO_DESFEZ');
  return estado.value === ESTADO.SIM
    ? t('PESSOA_PROXIMA.PRONTO.SIM.TITULO', { nome: nome.value })
    : t('PESSOA_PROXIMA.PRONTO.NAO.TITULO', { nome: nome.value });
});
// Com a conversa na mão de uma pessoa, ou esperando a equipe, a confirmação não promete uma resposta da IA.
const semIa = computed(() =>
  quandoAIaNaoAtende(props.conversa, usuario.value?.id)
);
const apoio = computed(() => {
  if (perguntando.value) return t('PESSOA_PROXIMA.PERGUNTA.APOIO');
  if (estado.value === ESTADO.NAO)
    return semIa.value ? '' : t('PESSOA_PROXIMA.PRONTO.NAO.APOIO');
  if (falhou.value)
    return t('PESSOA_PROXIMA.PRONTO.SIM.AINDA', { nome: nome.value });
  return semIa.value ? t(...semIa.value) : t('PESSOA_PROXIMA.PRONTO.SIM.APOIO');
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

<template>
  <section
    v-if="estado"
    ref="raiz"
    tabindex="-1"
    :aria-label="titulo"
    :data-estado="estado"
    data-pergunta-da-pessoa-proxima
    class="relative me-16 ms-2 mt-2 flex flex-wrap rounded-xl border border-n-weak bg-n-solid-2 px-4 py-3 text-sm text-n-slate-12 focus:outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
    :class="
      perguntando
        ? 'items-center gap-x-4 gap-y-3'
        : 'items-start gap-x-3 gap-y-1 md:flex-nowrap md:items-center'
    "
  >
    <span
      v-if="!perguntando"
      class="grid size-8 shrink-0 place-items-center rounded-full"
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
    <div
      class="min-w-0 flex-1"
      :class="perguntando && 'basis-full md:basis-72'"
    >
      <p
        class="m-0 text-balance text-base font-semibold leading-6"
        :class="perguntando && 'pe-9 md:pe-0'"
      >
        {{ titulo }}
      </p>
      <p
        v-if="apoio"
        class="m-0 text-pretty leading-5 text-n-slate-11"
        data-apoio
      >
        {{ apoio }}
      </p>
    </div>
    <Button
      v-if="!perguntando"
      type="button"
      variant="link"
      data-desfazer
      class="order-last -mb-1.5 ms-9 min-h-11 basis-full !justify-start md:order-none md:mb-0 md:ms-0 md:shrink-0 md:basis-auto"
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
    <div v-if="perguntando" class="flex w-full gap-2 md:w-auto">
      <Button
        v-for="resposta in respostas"
        :key="resposta.id"
        type="button"
        :variant="resposta.variante"
        :color="resposta.variante === 'solid' ? 'blue' : 'slate'"
        :data-resposta="resposta.id"
        class="!min-h-11 flex-1 !rounded-xl md:flex-none"
        :class="salvando === resposta.id && 'disabled:!opacity-100'"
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
      :class="perguntando && 'absolute end-0.5 top-0.5 md:static md:-mx-2'"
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
      class="m-0 flex basis-full items-start gap-1.5 font-medium text-n-ruby-11"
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
