<script setup>
import { computed, onMounted, ref } from 'vue';
import { useEventListener } from '@vueuse/core';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import VendasNoDirectAPI from 'dashboard/api/vendasNoDirect';
import { usePermissionGranted } from 'dashboard/composables/useCanManage';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { useCopiarLink } from 'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/useCopiarLink';
import {
  abrirOWhatsapp,
  marcarChamada,
} from 'dashboard/routes/dashboard/campaigns/metaAds/comentariosIa/venda/chamarNoWhatsapp';
import { relativeTime } from 'dashboard/routes/dashboard/campaigns/metaAds/metaAdsHelpers';

// Seus posts (#4010): quem precisa de você, no alto da página e num cartão só. Primeiro o Direct que ficou sem ninguém respondendo; depois, uma
// pessoa por linha, de qualquer post, perfil e período; por fim, o post que não começou a vender e os comentários sem resposta dos posts que a
// página mostra. A primeira vai em destaque, com o botão.
const props = defineProps({
  // Quantos comentários esperam resposta, nos posts do período. `ouMais`: a soma é "pelo menos".
  noComentario: { type: Number, default: 0 },
  ouMais: { type: Boolean, default: false },
});
const emit = defineEmits(['verComentarios']);

const VENDA = 'META_ADS_COMMENTS_AI.VENDA';
const FILA = 'META_ADS_COMMENTS_AI.FILA';
const PONTO = '·';
const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { copiado, copiar } = useCopiarLink();
const mexeNosAgentes = usePermissionGranted('autonomia_manage');

const faixa = ref({ waiting: [], stopped: [], not_started: [] });
// Sem a leitura, a faixa não aparece: o resto da página continua, e a próxima volta à tela lê de novo.
// Vale a última pergunta: a leitura que ficou para trás não devolve quem ela acabou de chamar.
let pergunta = 0;
// A marca que ainda está sendo gravada: a resposta dela já traz a lista, e ler agora a mostraria esperando.
let gravando = 0;
const ler = async () => {
  if (gravando) return;
  pergunta += 1;
  const minha = pergunta;
  try {
    const { data } = await VendasNoDirectAPI.get();
    if (minha === pergunta) faixa.value = data;
  } catch {
    // Fica com o que já mostrava.
  }
};
onMounted(ler);
// Voltou do WhatsApp ou da conversa em outra aba: quem já foi respondido sai.
useEventListener(document, 'visibilitychange', () => {
  if (!document.hidden) ler();
});

// { texto, tom, acao: { texto, tocar } }
const recado = ref(null);
const mexendo = ref(false);
const contar = (chave, nome, { tom = 'verde', acao } = {}) => {
  recado.value = {
    tom,
    texto: t(`${VENDA}.RECADO.${chave}`, { nome, Nome: nome }),
    acao,
  };
};
const nomeDe = pessoa => pessoa.name || t(`${FILA}.ALGUEM.INICIO`);
const marcar = async (pessoa, chamou) => {
  if (!pessoa.sale_id) return;
  pergunta += 1;
  const minha = pergunta;
  gravando += 1;
  const nova = await marcarChamada(pessoa, chamou);
  gravando -= 1;
  if (nova?.waiting && minha === pergunta) faixa.value = nova;
};
const tirar = pessoa => {
  faixa.value = {
    ...faixa.value,
    waiting: faixa.value.waiting.filter(({ id }) => id !== pessoa.id),
  };
};
const chamar = pessoa => {
  abrirOWhatsapp(pessoa);
  const antes = faixa.value;
  tirar(pessoa);
  marcar(pessoa, true);
  contar('ABRIMOS', nomeDe(pessoa), {
    acao: {
      texto: t(`${VENDA}.RECADO.AINDA_NAO`),
      tocar: () => {
        faixa.value = antes;
        marcar(pessoa, false);
        contar('VOLTOU_PARA_O_ALTO', nomeDe(pessoa), { tom: 'neutro' });
      },
    },
  });
};
// Com o Direct aberto, a conversa; fechado, o post de onde a pessoa veio, que responde no comentário dela.
const responder = pessoa => {
  const { comment, direct_open: aberto } = pessoa;
  const { accountId } = route.params;
  if (aberto || !comment?.comment_id) router.push(pessoa.conversation_path);
  else if (comment.ad_id)
    router.push({
      name: 'campaigns_meta_ads_cuidar',
      params: { accountId, adId: comment.ad_id },
    });
  else
    router.push({
      name: 'seus_posts_cuidar',
      params: { accountId, postId: comment.post_id },
      query: { perfil: comment.perfil },
    });
};
const porDeVolta = async ({ inbox_id: caixa, entry }) => {
  if (mexendo.value) return;
  mexendo.value = true;
  recado.value = null;
  try {
    await VendasNoDirectAPI.porDeVolta(caixa, entry);
    contar('VOLTOU_AO_DIRECT', entry.name);
  } catch {
    contar('NAO_DEU', '', { tom: 'neutro' });
  }
  await ler();
  mexendo.value = false;
};

const daVenda = (chave, extra) => t(`${VENDA}.${chave}`, extra);
const doDirect = parada => {
  const { inbox_id: id, entry, can_bring_back: pode } = parada;
  const saiu = entry?.action === 'poe';
  const nome = entry?.name;
  const alto = {
    id: `direct-${id}`,
    icone: 'i-lucide-message-circle-warning',
    titulo: daVenda('PAROU.TITULO'),
  };
  // Ninguém pode entrar com um toque: quem cuida dos agentes escolhe na tela deles.
  if (!pode && mexeNosAgentes.value)
    return {
      ...alto,
      texto: daVenda('PAROU.EM_AGENTES'),
      botao: daVenda('PAROU.ABRIR_AGENTES'),
      iconeDoBotao: 'i-lucide-arrow-right',
      tocar: () =>
        router.push({
          name: 'autonomia_agents_index',
          params: { accountId: route.params.accountId },
        }),
    };
  if (!pode)
    return {
      ...alto,
      texto: daVenda('PAROU.SEM_ACESSO'),
      botao: t(`${FILA}.${copiado.value ? 'COPIADO' : 'COPIAR'}`),
      iconeDoBotao: copiado.value ? 'i-lucide-check' : 'i-lucide-link',
      tocar: copiar,
    };
  return {
    ...alto,
    texto: daVenda('PAROU.TOQUE', { nome }),
    botao: daVenda(saiu ? 'PAROU.BOTAO' : 'PAROU.BOTAO_NOVA', { nome }),
    iconeDoBotao: saiu ? 'i-lucide-rotate-ccw' : 'i-lucide-arrow-right',
    indo: mexendo.value,
    tocar: () => porDeVolta(parada),
  };
};
const TIPO = {
  wants: ['QUER_COMPRAR', 'i-lucide-shopping-bag'],
  price: ['PERGUNTOU_PRECO', 'i-lucide-tag'],
  no_answer: ['SEM_RESPOSTA_NO_DIRECT', 'i-lucide-message-circle-question'],
};
const oQueDisse = ({ phone, best_time: horario, said }) => {
  if (phone)
    return horario
      ? daVenda('FILA.PREFERE', { horario })
      : daVenda('FILA.DEIXOU');
  return said ? `“${said}”` : '';
};
const daPessoa = pessoa => {
  const [tipo, icone] = TIPO[pessoa.kind];
  return {
    id: pessoa.id,
    icone,
    titulo: daVenda(`FILA.TITULO.${tipo}`, { Nome: nomeDe(pessoa) }),
    texto: oQueDisse(pessoa),
    telefone: pessoa.phone ? telefoneNoTexto(pessoa.phone) : '',
    quando: relativeTime(pessoa.at, locale.value, 'short'),
    botao: pessoa.phone ? daVenda('FILA.CHAMAR') : t(`${FILA}.BOTAO.RESPONDER`),
    iconeDoBotao: pessoa.phone ? 'i-lucide-message-circle' : 'i-lucide-reply',
    pessoa: true,
    tocar: () => (pessoa.phone ? chamar(pessoa) : responder(pessoa)),
  };
};
// O servidor tentou sozinho e não deu: abre no campo, com o que ela escreveu. O começo do texto diz qual post é. Em quem já vende (`selling`),
// o que não deu foi a mudança.
const naoComecou = ({
  kind,
  target_id: id,
  perfil,
  sells_text: texto,
  selling: vende,
}) => {
  const anuncio = kind === 'ad';
  const NAO = vende ? 'NAO_MUDOU' : 'NAO_COMECOU';
  const oQue = anuncio ? 'ANUNCIO' : 'POST';
  const { accountId } = route.params;
  return {
    id: `nao-comecou-${id}`,
    icone: 'i-lucide-shopping-bag',
    titulo: daVenda(`${NAO}.${vende ? 'TITULO' : oQue}`),
    naLinha: texto && daVenda(`${NAO}.NA_LINHA`, { texto }),
    texto: daVenda(`${NAO}.${texto ? 'TEXTO_DELA' : 'TEXTO'}`, { texto }),
    soSeta: true,
    botao: daVenda('NAO_COMECOU.BOTAO'),
    iconeDoBotao: 'i-lucide-arrow-right',
    tocar: () =>
      router.push(
        anuncio
          ? {
              name: 'campaigns_meta_ads_cuidar',
              params: { accountId, adId: id },
              query: { venda: 1 },
            }
          : {
              name: 'seus_posts_cuidar',
              params: { accountId, postId: id },
              query: { perfil, venda: 1 },
            }
      ),
  };
};
const linhas = computed(() => [
  ...faixa.value.stopped.map(doDirect),
  ...faixa.value.waiting.map(daPessoa),
]);
const dosComentarios = computed(
  () =>
    props.noComentario > 0 && {
      id: 'comentarios',
      icone: 'i-lucide-message-circle-question',
      titulo: t(
        `${VENDA}.FAIXA.${props.ouMais ? 'COMENTARIOS_OU_MAIS' : 'COMENTARIOS'}`,
        { count: props.noComentario },
        props.noComentario
      ),
      botao: t(`${FILA}.VER`),
      botaoGrande: daVenda('FAIXA.VER_COMENTARIOS'),
      iconeDoBotao: 'i-lucide-arrow-right',
      tocar: () => emit('verComentarios'),
    }
);
// Sempre à vista, embaixo de quem espera.
const depois = computed(() =>
  [
    ...(faixa.value.not_started || []).map(naoComecou),
    dosComentarios.value,
  ].filter(Boolean)
);
const primeira = computed(() => linhas.value[0] || depois.value[0]);
const outras = computed(() => linhas.value.slice(1));
const vendoTodas = ref(false);
// Uma a mais não vira "Ver mais 1 pessoa": aparece logo.
const NO_CURTO = 2;
const cabem = computed(() => outras.value.length <= NO_CURTO);
const visiveis = computed(() => [
  ...(vendoTodas.value || cabem.value
    ? outras.value
    : outras.value.slice(0, 1)),
]);
const escondidas = computed(() => outras.value.length - visiveis.value.length);
const embaixo = computed(() =>
  linhas.value.length ? depois.value : depois.value.slice(1)
);
const LINHA =
  'flex min-h-14 w-full items-center gap-4 rounded-none border-0 border-t border-solid border-n-amber-5 bg-transparent px-0 py-3 text-start focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11';
const TOM = {
  verde: ['bg-n-teal-3 text-n-teal-12', 'i-lucide-check'],
  neutro: ['bg-n-alpha-2 text-n-slate-12', 'i-lucide-info'],
};
</script>

<!-- eslint-disable-next-line vue/no-root-v-if -->
<template>
  <div v-if="recado || primeira" class="flex flex-col gap-4 lg:gap-6">
    <p
      v-if="recado"
      role="status"
      data-faixa-recado
      class="m-0 flex min-h-12 items-center gap-2 rounded-2xl px-4 py-2 text-base font-medium leading-6 md:px-6"
      :class="TOM[recado.tom][0]"
    >
      <span
        class="size-5 shrink-0"
        :class="TOM[recado.tom][1]"
        aria-hidden="true"
      />
      <span class="min-w-0 flex-1 break-words">{{ recado.texto }}</span>
      <button
        v-if="recado.acao"
        type="button"
        data-faixa-recado-acao
        class="-me-2 min-h-11 shrink-0 border-0 bg-transparent px-2 text-base font-semibold text-inherit underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-current"
        @click="recado.acao.tocar()"
      >
        {{ recado.acao.texto }}
      </button>
    </p>
    <section
      v-if="primeira"
      data-faixa-da-venda
      :aria-label="$t(`${VENDA}.FAIXA.NOME`)"
      class="flex flex-col rounded-2xl bg-n-amber-2 px-4 ring-1 ring-inset ring-n-amber-5 md:px-6"
    >
      <div
        class="flex flex-col gap-4 py-4 sm:flex-row sm:items-center md:py-6"
        :data-faixa-primeira="primeira.id"
      >
        <div class="flex min-w-0 flex-1 items-start gap-3">
          <span
            class="grid size-10 shrink-0 place-items-center rounded-xl bg-n-amber-4 text-n-amber-11"
            aria-hidden="true"
          >
            <span class="size-5" :class="primeira.icone" />
          </span>
          <div
            class="flex min-w-0 flex-col gap-1"
            :class="{
              'min-h-10 justify-center': !primeira.texto && !primeira.quando,
            }"
          >
            <h2
              class="m-0 break-words text-xl font-semibold leading-7 text-n-slate-12"
            >
              {{ primeira.titulo }}
            </h2>
            <p
              v-if="primeira.texto || primeira.quando"
              class="m-0 line-clamp-4 break-words text-base leading-6 text-n-slate-12"
            >
              {{ primeira.texto }}
              <template v-if="primeira.telefone">
                <span class="whitespace-nowrap">
                  {{ PONTO }} {{ primeira.telefone }}
                </span>
              </template>
              <template v-if="primeira.quando">
                <span v-if="primeira.texto" class="hidden sm:inline">
                  {{ ` ${PONTO} ` }}
                </span>
                <span class="block text-n-slate-11 sm:inline">
                  {{ primeira.quando }}
                </span>
              </template>
            </p>
          </div>
        </div>
        <button
          type="button"
          data-faixa-botao
          :aria-busy="primeira.indo ? 'true' : undefined"
          class="inline-flex min-h-14 w-full shrink-0 items-center justify-center gap-2 rounded-xl border-0 bg-n-blue-10 px-6 text-lg font-semibold text-white focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 sm:w-auto"
          @click="primeira.tocar()"
        >
          {{ primeira.botaoGrande || primeira.botao }}
          <span
            class="size-5 shrink-0"
            :class="
              primeira.indo
                ? 'i-lucide-loader-circle motion-safe:animate-spin'
                : primeira.iconeDoBotao
            "
            aria-hidden="true"
          />
        </button>
      </div>
      <button
        v-for="linha in visiveis"
        :key="linha.id"
        type="button"
        :data-faixa-linha="linha.id"
        :class="LINHA"
        @click="linha.tocar()"
      >
        <span
          class="min-w-0 flex-1 break-words text-base font-medium leading-6 text-n-slate-12"
        >
          {{ linha.titulo }}
          <template v-if="linha.quando">
            <span class="hidden sm:inline">{{ ` ${PONTO} ` }}</span>
            <span class="block text-n-slate-11 sm:inline">
              {{ linha.quando }}
            </span>
          </template>
        </span>
        <span
          class="relative inline-flex shrink-0 items-center gap-2 text-base font-medium text-n-blue-11"
        >
          <span class="sr-only sm:not-sr-only">{{ linha.botao }}</span>
          <span class="i-lucide-chevron-right size-5" aria-hidden="true" />
        </span>
      </button>
      <button
        v-if="outras.length && !cabem"
        type="button"
        data-faixa-ver-mais
        :aria-expanded="vendoTodas"
        :class="LINHA"
        @click="vendoTodas = !vendoTodas"
      >
        <span
          class="min-w-0 flex-1 text-base font-medium leading-6 text-n-blue-11"
        >
          {{
            vendoTodas
              ? $t(`${VENDA}.FAIXA.VER_MENOS`)
              : $t(`${VENDA}.FAIXA.VER_MAIS`, { count: escondidas }, escondidas)
          }}
        </span>
        <span
          class="size-5 shrink-0 text-n-blue-11"
          :class="vendoTodas ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
          aria-hidden="true"
        />
      </button>
      <button
        v-for="linha in embaixo"
        :key="linha.id"
        type="button"
        :data-faixa-linha="linha.id"
        :class="LINHA"
        @click="linha.tocar()"
      >
        <span
          class="line-clamp-2 min-w-0 flex-1 break-words text-base font-medium leading-6 text-n-slate-12"
        >
          {{ linha.naLinha || linha.titulo }}
        </span>
        <span
          class="relative inline-flex shrink-0 items-center gap-2 text-base font-medium text-n-blue-11"
        >
          <span :class="{ 'sr-only sm:not-sr-only': linha.soSeta }">
            {{ linha.botao }}
          </span>
          <span class="i-lucide-chevron-right size-5" aria-hidden="true" />
        </span>
      </button>
    </section>
  </div>
</template>
