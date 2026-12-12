<script setup>
// #3669 — "Perguntar antes de conversar" (era a aba "Formulário Chat Pré"). Ligar e desligar salva na hora, com
// "Salvo · Desfazer"; a mensagem e a lista de perguntas salvam no botão do cartão. As perguntas vêm do formulário salvo e
// dos campos personalizados da conta; para perguntar outra coisa, a pessoa cria um campo e ele aparece aqui.
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import BotaoMaisOpcoes from './BotaoMaisOpcoes.vue';
import LinhaComChave from './LinhaComChave.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import { useSalvarNoCanal } from './useSalvarNoCanal';
import { moverPergunta, perguntasDoCanal } from './perguntasDoChat';

const props = defineProps({
  inbox: { type: Object, required: true },
  travada: { type: Boolean, default: false },
  quemMuda: { type: String, default: '' },
});

// Para a prévia: { perguntar, mensagem, perguntas: [rótulos ligados] }.
const previa = defineModel('previa', { type: Object, default: () => ({}) });

// Os textos padrão em inglês só viram português para quem usa o painel em português: é o idioma de quem atende o site.
const { t, locale } = useI18n();
const traduzPerguntas = () => !props.travada && locale.value.startsWith('pt');
const id = useId();
const atributos = useMapGetter('attributes/getAttributes');
const chave = useSalvarNoCanal(() => props.inbox.id);
const lista = useSalvarNoCanal(() => props.inbox.id);

const traduzir = ({ nome, campo }) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.PADRAO.${nome}.${campo}`);

const doCanal = () => {
  const lido = perguntasDoCanal({
    inbox: props.inbox,
    atributos: atributos.value || [],
    traduzir: traduzPerguntas() ? traduzir : null,
  });
  return {
    ...lido,
    mensagem:
      lido.mensagem === null
        ? t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.MENSAGEM_PADRAO')
        : lido.mensagem,
  };
};

// Quem só pode ver lê o que o site mostra; se o cliente vê o padrão em inglês, a tela diz o quê (as perguntas ou só a
// mensagem) e quem resolve. Pergunta desligada em inglês não aparece no site, então não vira aviso.
const siteEmIngles = computed(() => {
  if (!props.travada) return '';
  const lido = perguntasDoCanal({
    inbox: props.inbox,
    atributos: atributos.value || [],
    traduzir: () => '',
  });
  if (lido.perguntasEmIngles) return 'perguntas';
  return lido.mensagemEmIngles ? 'mensagem' : '';
});

// O aviso diz a quem pedir pelo nome, como o aviso do cabeçalho; sem nome, "quem cuida da conta".
const quemPede = computed(
  () =>
    props.quemMuda ||
    t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.QUEM_CUIDA_DA_CONTA')
);

const perguntar = ref(Boolean(props.inbox.pre_chat_form_enabled));
const inicial = doCanal();
const mensagem = ref(inicial.mensagem);
const perguntas = ref(inicial.perguntas);
const traduziu = ref(inicial.traduziu);
// Sem pergunta ligada em inglês, o aviso fala só da mensagem: "as perguntas em inglês" contradiria "só a mensagem".
const soAMensagemEmIngles = ref(!inicial.perguntasEmIngles);
const lidoPorUltimo = ref(
  JSON.stringify([inicial.mensagem.trim(), inicial.perguntas])
);
const abertas = ref(new Set());
// Ligada, a lista aparece curta (pergunta e se é obrigatória). Mensagem, texto, ordem e obrigatória/opcional ficam em
// "Ajustar as perguntas".
const ajustando = ref(false);

watch(
  () => props.inbox.pre_chat_form_enabled,
  novo => {
    if (chave.estado.value !== 'erro') perguntar.value = Boolean(novo);
  }
);
// O servidor ou a lista de campos personalizados mudou: o que não está sendo editado acompanha.
watch(
  () => [props.inbox.pre_chat_form_options, atributos.value],
  () => {
    const editando =
      JSON.stringify([mensagem.value.trim(), perguntas.value]) !==
      lidoPorUltimo.value;
    const lido = doCanal();
    lidoPorUltimo.value = JSON.stringify([
      lido.mensagem.trim(),
      lido.perguntas,
    ]);
    if (editando) return;
    mensagem.value = lido.mensagem;
    perguntas.value = lido.perguntas;
    traduziu.value = lido.traduziu;
    soAMensagemEmIngles.value = !lido.perguntasEmIngles;
  },
  { deep: true }
);

// A prévia mostra o que o cliente vê no site. Enquanto o português é só proposta (nada mexido, nada salvo), ela mostra o
// texto salvo, em inglês, como o aviso diz; depois de mexer, mostra o que a pessoa está montando.
const mexeu = () =>
  JSON.stringify([mensagem.value.trim(), perguntas.value]) !==
  lidoPorUltimo.value;
watch(
  [perguntar, mensagem, perguntas, traduziu, lidoPorUltimo],
  () => {
    const doSite =
      traduziu.value && !mexeu()
        ? perguntasDoCanal({
            inbox: props.inbox,
            atributos: atributos.value || [],
            traduzir: null,
          })
        : { mensagem: mensagem.value, perguntas: perguntas.value };
    previa.value = {
      perguntar: perguntar.value,
      mensagem: doSite.mensagem,
      perguntas: doSite.perguntas
        .filter(pergunta => pergunta.enabled)
        .map(pergunta => pergunta.label),
    };
  },
  { deep: true, immediate: true }
);

const opcoesDaLista = () => ({
  pre_chat_message: mensagem.value.trim(),
  pre_chat_fields: perguntas.value,
});

// Ligar com as perguntas ainda no texto padrão em inglês já salva o português junto: o cliente não vê "Email Id" no site
// enquanto a prévia mostra "Seu e-mail".
const ligar = async novo => {
  if (props.travada) return;
  perguntar.value = novo;
  const comTexto = novo && traduziu.value;
  const salvou = await chave.salvar(
    {
      channel: {
        pre_chat_form_enabled: novo,
        ...(comTexto && { pre_chat_form_options: opcoesDaLista() }),
      },
    },
    {
      channel: {
        pre_chat_form_enabled: !novo,
        ...(comTexto && {
          pre_chat_form_options: props.inbox.pre_chat_form_options,
        }),
      },
    }
  );
  if (salvou && comTexto) traduziu.value = false;
};

const mudarPergunta = (indice, campo, valor) => {
  perguntas.value = perguntas.value.map((pergunta, i) =>
    i === indice ? { ...pergunta, [campo]: valor } : pergunta
  );
};
const mover = (indice, passo) => {
  perguntas.value = moverPergunta(perguntas.value, indice, passo);
};
const alternarTexto = nome => {
  const novas = new Set(abertas.value);
  if (novas.has(nome)) novas.delete(nome);
  else novas.add(nome);
  abertas.value = novas;
};

// Fora do ajuste, uma linha só diz o que o cliente responde.
const resumoDasPerguntas = computed(() =>
  perguntas.value
    .filter(pergunta => pergunta.enabled)
    .map(pergunta =>
      pergunta.required
        ? pergunta.label
        : t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.NO_RESUMO_OPCIONAL', {
            pergunta: pergunta.label,
          })
    )
    .join(' · ')
);
const nenhumaLigada = computed(
  () => !perguntas.value.some(pergunta => pergunta.enabled)
);

const salvarPerguntas = async () => {
  const salvou = await lista.salvar({
    channel: { pre_chat_form_options: opcoesDaLista() },
  });
  if (salvou) traduziu.value = false;
  return salvou;
};

// Para o aviso de sair sem salvar (NoSeuSite): a mensagem ou as perguntas mudaram desde o que veio do canal.
const pendente = computed(
  () =>
    !props.travada &&
    perguntar.value &&
    // Só traduzidas aqui também conta: no site elas continuam em inglês até salvar.
    (traduziu.value ||
      JSON.stringify([mensagem.value.trim(), perguntas.value]) !==
        lidoPorUltimo.value)
);
// Só a tradução está pendente (a pessoa não mexeu): o aviso de sair diz isso, e não "você mudou".
const soTraducao = computed(
  () =>
    pendente.value &&
    JSON.stringify([mensagem.value.trim(), perguntas.value]) ===
      lidoPorUltimo.value
);
defineExpose({ pendente, soTraducao, salvarPendente: salvarPerguntas });
// Fechou "Ajustar" com mudança sem salvar: o aviso e o botão continuam à vista, nada some calado.
const editouFechado = computed(
  () => !ajustando.value && pendente.value && !traduziu.value
);

const apoioDa = pergunta => {
  // Para quem só vê, o "Desligado" com o cadeado já diz isso.
  if (!pergunta.enabled)
    return props.travada
      ? ''
      : t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.NAO_PERGUNTA');
  // Ajustando, o controle "Obrigatória/Opcional" logo abaixo já diz.
  if (ajustando.value) return '';
  return pergunta.required
    ? t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.OBRIGATORIA')
    : t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.OPCIONAL');
};
</script>

<template>
  <section
    class="flex flex-col gap-4 p-5 shadow-sm sm:p-6 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    data-cartao="perguntas"
    :aria-labelledby="`${id}-titulo`"
  >
    <h3 :id="`${id}-titulo`" class="sr-only">
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.TITULO') }}
    </h3>
    <LinhaComChave
      :model-value="perguntar"
      :titulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.TITULO')"
      :apoio="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.APOIO')"
      :travada="travada"
      class="-my-2 [&_[data-linha-titulo]]:text-lg"
      data-perguntar
      @update:model-value="ligar"
    />
    <SalvoDesfazer
      v-if="!travada && chave.estado.value"
      :estado="chave.estado.value"
      :falhas="chave.falhas.value"
      :inbox="inbox"
      :pode-desfazer="chave.podeDesfazer()"
      @desfazer="chave.desfazer"
      @tentar-de-novo="chave.tentarDeNovo"
    />

    <template v-if="perguntar">
      <div
        v-if="traduziu && !travada && !ajustando"
        class="flex flex-col items-start gap-3 px-4 py-3 rounded-xl bg-n-blue-2 sm:flex-row sm:items-center"
        data-traduzimos
      >
        <p class="flex items-start flex-1 gap-3 m-0 text-sm text-n-slate-12">
          <span
            class="i-lucide-languages size-4 shrink-0 mt-0.5 text-n-blue-11"
            aria-hidden="true"
          />
          {{
            soAMensagemEmIngles
              ? $t(
                  'CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.TRADUZIMOS_MENSAGEM',
                  { mensagem: mensagem.trim() }
                )
              : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.TRADUZIMOS')
          }}
        </p>
        <BotaoDaJornada
          secundario
          icone="i-lucide-languages"
          data-deixar-em-portugues
          :rotulo="
            $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.EM_PORTUGUES')
          "
          :carregando="lista.estado.value === 'salvando'"
          @click="salvarPerguntas"
        />
      </div>
      <p
        v-else-if="siteEmIngles"
        class="flex items-start gap-3 px-4 py-3 m-0 text-sm rounded-xl bg-n-amber-2 text-n-slate-12"
        data-site-em-ingles
      >
        <span
          class="i-lucide-languages size-4 shrink-0 mt-0.5 text-n-amber-11"
          aria-hidden="true"
        />
        {{
          siteEmIngles === 'perguntas'
            ? $t(
                'CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.EM_INGLES_SO_VER',
                {
                  quem: quemPede,
                }
              )
            : $t(
                'CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.MENSAGEM_EM_INGLES_SO_VER',
                { quem: quemPede }
              )
        }}
      </p>

      <p
        v-if="!ajustando"
        class="flex items-start gap-3 px-4 py-3 m-0 text-sm rounded-xl bg-n-alpha-1 text-n-slate-12"
        data-resumo-das-perguntas
      >
        <span
          class="i-lucide-list-checks size-4 shrink-0 mt-0.5 text-n-slate-11"
          aria-hidden="true"
        />
        <span>
          <span class="text-n-slate-11">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.RESPONDE') }}
          </span>
          {{
            resumoDasPerguntas ||
            $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.SO_A_MENSAGEM')
          }}
        </span>
      </p>
      <BotaoMaisOpcoes
        v-if="!travada"
        v-model="ajustando"
        :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.AJUSTAR')"
        :resumo="
          $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.AJUSTAR_RESUMO')
        "
      />

      <div v-if="ajustando" class="flex flex-col gap-2">
        <label
          :for="`${id}-mensagem`"
          class="text-sm font-semibold text-n-slate-12"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.MENSAGEM') }}
        </label>
        <textarea
          :id="`${id}-mensagem`"
          v-model="mensagem"
          rows="3"
          :readonly="travada"
          class="w-full h-auto px-4 py-3 mb-0 text-base resize-none rounded-xl bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9 read-only:bg-n-alpha-1"
          data-mensagem
        />
      </div>

      <ul
        v-if="ajustando"
        class="p-0 m-0 overflow-hidden list-none divide-y rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 divide-n-weak"
        data-lista-de-perguntas
      >
        <li
          v-for="(pergunta, indice) in perguntas"
          :key="pergunta.name"
          class="flex flex-col px-4"
          :data-pergunta="pergunta.name"
        >
          <LinhaComChave
            :model-value="pergunta.enabled"
            :titulo="pergunta.label"
            :apoio="apoioDa(pergunta)"
            :travada="travada"
            @update:model-value="mudarPergunta(indice, 'enabled', $event)"
          />
          <div
            v-if="ajustando && pergunta.enabled && !travada"
            class="flex flex-wrap items-center gap-2 pb-3"
          >
            <div
              class="inline-flex p-1 rounded-xl bg-n-alpha-1"
              role="group"
              :aria-label="
                $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.RESPOSTA', {
                  pergunta: pergunta.label,
                })
              "
            >
              <button
                v-for="obrigatoria in [true, false]"
                :key="String(obrigatoria)"
                type="button"
                :aria-pressed="pergunta.required === obrigatoria"
                class="px-3 text-sm font-semibold transition rounded-lg min-h-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
                :class="
                  pergunta.required === obrigatoria
                    ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
                    : 'text-n-slate-11 hover:text-n-slate-12'
                "
                :data-obrigatoria="obrigatoria"
                @click="mudarPergunta(indice, 'required', obrigatoria)"
              >
                {{
                  obrigatoria
                    ? $t(
                        'CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.OBRIGATORIA'
                      )
                    : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.OPCIONAL')
                }}
              </button>
            </div>
            <button
              type="button"
              class="px-2 text-sm font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              :aria-expanded="abertas.has(pergunta.name)"
              data-mudar-texto
              @click="alternarTexto(pergunta.name)"
            >
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.MUDAR_TEXTO') }}
            </button>
            <span class="flex-1" />
            <button
              type="button"
              class="grid rounded-lg size-11 place-items-center text-n-slate-11 hover:bg-n-alpha-2 disabled:opacity-40 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              :disabled="indice === 0"
              :aria-label="
                $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.SUBIR', {
                  pergunta: pergunta.label,
                })
              "
              @click="mover(indice, -1)"
            >
              <span class="i-lucide-arrow-up size-4" aria-hidden="true" />
            </button>
            <button
              type="button"
              class="grid rounded-lg size-11 place-items-center text-n-slate-11 hover:bg-n-alpha-2 disabled:opacity-40 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              :disabled="indice === perguntas.length - 1"
              :aria-label="
                $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.DESCER', {
                  pergunta: pergunta.label,
                })
              "
              @click="mover(indice, 1)"
            >
              <span class="i-lucide-arrow-down size-4" aria-hidden="true" />
            </button>
          </div>
          <div
            v-if="
              ajustando &&
              pergunta.enabled &&
              !travada &&
              abertas.has(pergunta.name)
            "
            class="grid gap-3 pb-4 sm:grid-cols-2"
          >
            <label
              class="flex flex-col gap-1.5 text-sm font-semibold text-n-slate-12"
            >
              {{
                $t(
                  'CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.TEXTO_DA_PERGUNTA'
                )
              }}
              <input
                :value="pergunta.label"
                type="text"
                class="reset-base w-full px-3 mb-0 text-base font-normal rounded-xl min-h-11 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9"
                @input="mudarPergunta(indice, 'label', $event.target.value)"
              />
            </label>
            <label
              class="flex flex-col gap-1.5 text-sm font-semibold text-n-slate-12"
            >
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.EXEMPLO') }}
              <input
                :value="pergunta.placeholder"
                type="text"
                class="reset-base w-full px-3 mb-0 text-base font-normal rounded-xl min-h-11 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9"
                @input="
                  mudarPergunta(indice, 'placeholder', $event.target.value)
                "
              />
            </label>
          </div>
        </li>
      </ul>

      <p v-if="ajustando && !travada" class="m-0 text-sm text-n-slate-11">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.OUTRA') }}
        <!-- Em outra aba: o que a pessoa escreveu aqui continua na tela. -->
        <a
          :href="
            $router.resolve({
              name: 'attributes_list',
              params: { accountId: $route.params.accountId },
            }).href
          "
          target="_blank"
          rel="noopener noreferrer"
          class="font-semibold underline text-n-blue-11 underline-offset-4"
          data-criar-campo
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.CRIAR_CAMPO') }}
        </a>
      </p>

      <div
        v-if="!travada && (ajustando || editouFechado || lista.estado.value)"
        class="flex flex-col items-start gap-2"
      >
        <p
          v-if="ajustando && nenhumaLigada"
          class="flex items-start gap-2 m-0 text-sm text-n-amber-11"
          data-nenhuma-ligada
        >
          <span
            class="i-lucide-info size-4 shrink-0 mt-0.5"
            aria-hidden="true"
          />
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.NENHUMA') }}
        </p>
        <p
          v-else-if="pendente && !traduziu && lista.estado.value !== 'salvando'"
          class="flex items-start gap-2 m-0 text-sm text-n-amber-11"
          data-perguntas-pendentes
        >
          <span
            class="i-lucide-circle-dot size-4 shrink-0 mt-0.5"
            aria-hidden="true"
          />
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.PENDENTE') }}
        </p>
        <BotaoDaJornada
          v-if="ajustando || editouFechado"
          data-salvar-perguntas
          :secundario="!pendente"
          :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.PERGUNTAS.SALVAR')"
          :carregando="lista.estado.value === 'salvando'"
          @click="salvarPerguntas"
        />
        <SalvoDesfazer
          v-if="lista.estado.value && lista.estado.value !== 'salvando'"
          :estado="lista.estado.value"
          :falhas="lista.falhas.value"
          :inbox="inbox"
          @tentar-de-novo="lista.tentarDeNovo"
        />
      </div>
    </template>
  </section>
</template>
