=================
llvm 循环分析总结
=================

:author: xiehuc<xiehuc@gmail.com>

.. include:: <isoamsa.txt>
.. include:: <isoamsb.txt>
.. include:: definitions.rst

.. contents::

1. 现状
========

现在已经可以使用 ``llvm::Loop::getCanonicalInductionVariable`` 函数来获取标准
循环变量i（满足从0开始，递增1的一个变量）。并且能够写出获取循环终止条件的函数了
。现在终止条件是一个内部的临时变量，需要溯源到源代码可寻的变量。这一步也已经完
成，实际上LLVM的变量的定义是不同于c语言的。c语言中的变量的赋值是有明显的储存读
取过程，但是llvm的变量是 **替换** ，也就是说类似 ``%a = b`` 这类，可以将以后的
所有出现的a都用b来代替。类似于宏，或者语义别名。直接打印这个变量就是这个变量的
内容。因此我们可以通过 ``%bnd = add %a, %b`` 获取到 ``%a`` 和 ``%b`` ，然后再二
叉递归的打印 ``%a`` , ``%b`` 直到遇到访问内存语句。通常访存语句不可精简，并且参
数都是源代码可寻的，因此完成了我们的目标

2. 问题
========

代码种类太多，写的函数不能够很好的工作于许多特例情况，需要继续优化，另外限制条
件太严格，只能对于标准循环变量进行分析，导致在测试NPB的bt.A的时候大量的分析失败
。

3. 需要的尝试
=============

下一步尝试研究llvm的循环变量标准化函数，测试其工作的范围，是不是总是可用的，为
什么分析NPB的时候大量的分析失败。同时尝试处理一般的循环变量。

4. 分析日志
============

分析工作主要围绕 *bt.A.opt3.bc* 和 *cgpop_db.opt3.bc* , 首先opt3表示之前用
``opt -O3`` 优化过,优化之后能够简化结构,方便分析.另外一些分析工作有要求,必须要
经过处理.所以如果是希望获取一个原始程序的性能模型,将会比经过优化的程序的分析更
加困难.

分析方法
----------

分析工作需要结合多个文件,首先使用::

   opt -load src/libLLVMPred.so -analyze -loop-cycle input.bc output.bc

来产生输出,现阶段代码对于不能分析的循环都会输出 ``cycles: unknow`` .然后对于所
有不能分析的循环都去分析原因,再一个一个的修复,由此来从特殊到一般.

首先使用 cfg(svg格式,可以用浏览器查看) 寻找到循环的位置,简单看一下,了解其大概结
构.然后打开 ir文件(ll格式) 再认真分析数据依赖.找出原因. 这个文档的意义在于将那
些不重复的原因都列举出来,方便理解最后的代码.

`bt.A.opt3`__
---------------

__ bt.A.opt3/bt.A.opt3.ll

完整的分析结果见 `output.txt`__

__ bt.A.opt3/output.txt

function: main__
~~~~~~~~~~~~~~~~~~~

__ bt.A.opt3/main.svg

**Loop**: %"38.i"<header><exiting>,%"43.i",%"41.i",%"39.i",%"38.backedge.i"<latch>

    这个循环使用的是 `新生成`__ 的bitcode来分析的,
    在header处退出,不满足TrueExit条件,结束使用switch,多分支结构

    __ bt.A.opt3/main.new.svg


.. _`memory-analysis`:

**Loop**: %"20.i"<header>,%"22.i",%"23.i"<latch><exiting>

    使用load/store控制归纳变量,需要memory depend 分析.
    
虽然 memory dependency分析感觉很高大上,但是这里的只是简单的分析工作, 首先,如果
发现归纳变量是一个load指令而不是PHINode,就可以猜测大概是属于这种情况了.例如::

    %179 = load i32* %step.i, align 4

可以了解 ``%step.i`` 是对应于内存中的归纳变量,这里直接把 ``%step.i`` 的使用情况
拿出来,如果只有2次store,那么很可能一次是赋初始值,一次是赋递增值.对于初始值的情
况,参数至少应该是一个循环不变量(常数,或者在内存中没有更改),然而对于递进量,这里
假设它是一个加法指令.于是在后面的分析中,会对初始值,递进值进行一系列的测试,以保
证推断是正确的.这样就解决了这个循环的分析工作.

本来上面的分析已经能够解决这个问题了,但是在 `内存依赖分析2
<memory-analysis2_>`_ 中增加的定义要求开始值在predecessor中,而这里开始值离得更
远一些,在predecessor的前面,所以这里需要再改一下定义,在Domainator树上假设的开始
值支配循环的头节点,并且最近,则认为是开始值.

现在要使用llvm的Domainator树又太Heavy了,它是一个单独的FunctionPass,所以为了实现
简化,我们弱化定义,如果这个疑似开始值在predecessor的前趋中,那么也算是开始值.也就
是说搜索深度2(距离header),这样实现起来就非常的简单了.

function: initialize__
~~~~~~~~~~~~~~~~~~~~~~~~

__ bt.A.opt3/initialize.svg

**Loop**: %"49"<header>,%"52",%"53"<latch><exiting>

    Predecessor不是Preheader,放宽条件即可.

**Loop**: %"52"<header><latch><exiting>

    Predecessor不是Preheader,(%49 |srarr| %53),放宽条件即可.

关于 predecessor和preheader的定义参见 [cookbook] 在优化方面的不同,也就是什么时
候用predecessor不该用preheader,什么时候用preheader不该用predecessor还没有找到相
关的描述材料,现在先统一放宽条件.

.. _addfirst:

**Loop**: %"20"<header><latch><exiting>

    一般循环都是先比较再加,这个循环是先加再比较.所以分析的时候需要判断一下,如果
    是先加再比较那么循环次数应该是 `End-Step-Start` (End是结束条件,Start是起始
    条件,Step是步进量,先假设为1)

function: `compute_rhs`__ 
~~~~~~~~~~~~~~~~~~~~~~~~~~

__ bt.A.opt3/compute_rhs.svg

**Loop**: %"87"<header>,%"87.93_crit_edge",%"88.preheader",%"88",%"93"<latch><exiting>

    .. note:: *这个Loop是使用了新的bt.A.opt3.bc(带debug符号)分析得到的.所以附带的ir文件没有*

        .. code::

            Loop at depth 2 containing: %"87"<header>,%"87.93_crit_edge",
                    %"88.preheader",%"88",%"93"<latch><exiting>
                Loop at depth 3 containing: %"88"<header><latch><exiting>
            loop simplify:0
            loop  depth:2
              %1401 = phi i32 [ %.pre-phi30, %"93" ], [ 3, %"87.preheader" ], 
                    !dbg !309
            start value:i32 3
            ind   value:  %1401 = phi i32 [ %.pre-phi30, %"93" ], 
                    [ 3, %"87.preheader" ], !dbg !309
            next  value:  %.pre-phi30 = phi i32 [ %.pre29, %"87.93_crit_edge" ], 
                    [ %1413, %"88" ], !dbg !309
            end   value:  %1561 = icmp eq i32 %1401, %924, !dbg !309
            Failed at:137
            cycles:unknow

    这里实际上是因为循环内有一个分支选择,造成了next是一个PHINode节点,为了了解为
    什么会编译成这样,有必要追溯到源代码看看源码是怎么写的. 这里就需要使用debug
    信息了, 令人疑惑的是上面写着debug的metadata node(以下简称 *MD* )是 ``!309``
    号节点,但是ll文件中搜索到是 ``!837`` 节点. 

    LLVM的 debug_ 信息的记录比较复杂,我现在也没有看得很明白,大体上可以猜一下::

        !837 = metadata !{i32 250, i32 0, metadata !65, null}
        !65 = metadata !{i32 786478, metadata !63, metadata !66, metadata
        !"compute_rhs_", metadata !"compute_rhs_", metadata !"compute_rhs_",
        i32 4, metadata !8, i1 false, i1 true, i32 0, i32 0, null, i32 0, i1
        false, void ()* @compute_rhs_, null, null, metadata !4, i32 4} ; [
        DW_TAG_subprogram ] [line 4] [def] [compute_rhs_]

    第一个参数是local information,分别是 *line number, column number, scope,
    and original scope* ,知道是在250行就足够了,第二个参数是说明了在
    ``compute_rhs_`` 函数中,

    .. _debug: http://llvm.org/docs/SourceLevelDebugging.html

    综合各种信息,可以了解到,这个分支是由于 *while* 循环改写为 *until* 循环作出
    的改变. 也就是 *while* = *if* + *until* ,fortran的源代码如下::
    
        do j = 3, grid_points(2)-4
           do i = 1,grid_points(1)-2
              do m = 1, 5
                 rhs(m,i,j,k) = rhs(m,i,j,k) - dssp * 
                        (  u(m,i,j-2,k) - 4.0d0*u(m,i,j-1,k) + 
                        6.0*u(m,i,j,k) - 4.0d0*u(m,i,j+1,k) + 
                        u(m,i,j+2,k) )
              enddo
           enddo
        enddo

    外层循环的if是在"86",until是在93,内层循环的if是在87,until是在88

    最后,分析了这么多再返回来看这个循环的次数,依然是 *End-Start* ,两个分支的
    next都是加1.

    新增加判断条件,如果next是一个phi node,那么迭代验证next的所有incoming值是否
    满足以前next的定义,并且需要验证所有分支的递增量都相等.

function: `x_solve`__
~~~~~~~~~~~~~~~~~~~~~~~~

__ bt.A.opt3/x_solve.svg

**Loop**: %"5"<header>, %"6.preheader", %"6", %"7.preheader", %"7",
%"8.loopexit", %"8", %"9.preheader", %"9", %"10.loopexit", %"10", %"11",
%"12.loopexit", %"12", %"13.preheader", %"13", %"14", %"17", %"18",
%"19"<exiting>, %"19.5_crit_edge"<latch>

    这个循环是由于latch和exiting并不在一起,然后不满足真退出的定义,这里需要修改
    真退出的定义,原来是 *循环的回边所在的退出为真退出* 现在加入 *只有一个退出自
    动成为真退出*

**Loop**: %"13"<header>,%"14",%"17"<latch><exiting>

    递增数为-1,需要额外处理,改进之后的逻辑增加了除以递增数的步骤,并且针对1和-1
    进行了优化.正常的计算公式是 :math:`\frac {End-Start-(addfirst)*Step} {Step}` addfirst是在
    `先加再比较 <addfirst_>`_ 中描述的第三种情况.如果是 *Step* 为 1,则不用最后的除法,如果
    *Step* 为-1,则整个公式重写为 *Start-End+addfirst*Step* ,如果 *Step* 只是一
    般的负数,则还是按照原公式.因为除法是不可避免的,除以负数也没什么问题.

function: verify__
~~~~~~~~~~~~~~~~~~~~~

__ bt.A.opt3/verify.svg

.. _`memory-analysis2`:

**Loop**: %"62"<header>,%"64",%"65",%"66",%"63",%"67"<latch><exiting>

**Loop**: %"52"<header>,%"54",%"55",%"56",%"53",%"57"<latch><exiting>

    两者都是属于 `内存依赖分析 <memory-analysis_>`_ 的循环, 但是其store数量为6,
    造成了分析失败.实际上是因为这个函数中有两个循环,都共用了归纳变量.导致分析的
    时候重叠了.

解决这个问题的思路也比较简单,修改上面的定义,使得假设的初始值必须在 predecessor
中,并且predecessor中的store操作只能有1次(否值不知道哪个是初始值),假设的递增值必
须在循环内部,并且循环内部的store操作只能有一次(否则会出现赋值混乱,假设失败),不
过可能还会出现另外一个问题,就是嵌套循环的时候,次数统计会出现冲突)
数量的统计会出现冲突)

`cgpop_db.opt3`__
--------------------

__ cgpop_db.opt3/cgpop_db.opt3.ll

完整的分析结果见: `output.txt`__

__ cgpop_db.opt3/output.txt

function: `__io_serial_MOD_read_appmd`__
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

__ cgpop_db.opt3/read_appmd.svg

**Loop**: %"37"<header><latch><exiting>

   这个循环是使用了icmp sgt 而不是 icmp eq 因而无法分析,对于 `>` 而言,大体上的
   逻辑是和eq相等的.但是循环在False的时候退出,也就是循环在 :math:`\le` 时候继续
   执行,而 icmp eq的情况是 :math:`\ne`,两者相差一个步进(一般为1),需要注意.

   同时,结合 `addfirst <addfirst_>`_ 的情况,要额外的减一个步进,所以之后就改为先
   用一个标志量 *OneStep* 计算,最后再根据结果执行额外的加一减一,因为如果是直接
   在后面用Builder添加指令,由于左操作数不一定是常数,在没哟执行优化的情况下,不会
   执行化减(执行优化了,就会把我们插入的死代码删除了).

function: `__simple_domain_MOD_init_domain_blocks`__
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

__ cgpop_db.opt3/init_domain_blocks.svg

**Loop**: %"57"<header><exiting>,
%__simple_blocks_MOD_get_block_parameter.exit<exiting>, %"3.i", %"6.i",
%__simple_blocks_MOD_getewblockindex.exit<exiting>, %"3.i7", %"6.i8",
%__simple_blocks_MOD_getnsblockindex.exit<exiting>, %"3.i24", %"6.i25",
%__simple_blocks_MOD_getewblockindex.exit31, %"4.i33",
%__simple_blocks_MOD_get_block_id.exit, %"4.i36",
%__simple_blocks_MOD_get_block_id.exit39, %"4.i41",
%__simple_blocks_MOD_get_block_id.exit44, %"4.i46",
%__simple_blocks_MOD_get_block_id.exit49, %"4.i51",
%__simple_blocks_MOD_get_block_id.exit54, %"4.i66",
%__simple_blocks_MOD_get_block_id.exit69, %"4.i61",
%__simple_blocks_MOD_get_block_id.exit64, %"4.i56",
%__simple_blocks_MOD_get_block_id.exit59<exiting>,
%__simple_blocks_MOD_get_block_id.exit59.57_crit_edge<latch>

    同 `出口不可达 <exit-unreachable_>`_

**Loop**: %"7"<header><latch><exiting>

    这个循环是使用的 *<* 来比较导致了分析失败,通过追溯源代码,发现是一个不定次数
    循环,故暂不分析.

function: `__linear_MOD_initdof`__
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

__ cgpop_db.opt3/initdof.svg

**Loop**: %"74"<header><latch><exiting>

    该循环是由于入口超过1个,非常的麻烦,好在无论哪个入口开始值都是一样的,还凑合
    能够得到结论.

    加入验证,如果是入口地址超过一个则判断两个入口的值是否相等,相等的话则继续分
    析.

**Loop**:  %"50"<header><exiting>,
%__simple_blocks_MOD_get_block_parameter.exit26, %"3.i", %"4.i27",
%__simple_blocks_MOD_get_proc_id.exit, %"3.i31", %"4.i32",
%__simple_blocks_MOD_get_proc_id.exit34, %"51", %"53.loopexit", %"53",
%"3.i35", %"4.i36", %__simple_blocks_MOD_get_proc_id.exit38, %"3.i39",
%"4.i40", %__simple_blocks_MOD_get_proc_id.exit42, %"3.i43", %"4.i44",
%__simple_blocks_MOD_get_proc_id.exit46, %"54", %"56.loopexit", %"56",
%"3.i50", %"4.i51", %__simple_blocks_MOD_get_proc_id.exit53, %"3.i66",
%"4.i67", %__simple_blocks_MOD_get_proc_id.exit69, %"57", %"59.loopexit",
%"59", %"3.i70", %"4.i71", %__simple_blocks_MOD_get_proc_id.exit73, %"60",
%"62"<exiting>, %"62.50_crit_edge"<latch>

    这个循环虽然有两个出口,但是其中一个出口是不可到达(结束程序),所以实际上真退
    出开始能够得出的.

function: `__iounitsmod_MOD_iounitsget`__
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

__ cgpop_db.opt3/iounitsget.svg

.. _`exit-unreachable`:

**Loop**: %"5"<header>,%"5.9_crit_edge",%"6"<exiting>,%"8",%"9"<latch><exiting>

    这个循环是由于猜测出来的归纳变量是一个重叠的phi node也就是 *induction = phi
    [induction] [induction]* 最后再加入了一个判断,如果是castoff之后两个操作数都
    相等的话,则考虑解重叠,还原出真正的induction

5. 结果验证
==============

运行程序有两种方法::

   opt -load src/libLLVMPred.so -analyze -loop-cycle bt.A.opt3.bc

以后会逐渐的趋向后者,因为那是LLVM的标准做法.获得结果,一个典型的循环分析的输出格式如下::

    Loop at depth 1 containing: %"12.i"<header><exiting>,%"13.i"<latch><exiting>
    loop simplify:1
    loop  depth:1
      %indvars.iv.i = phi i64 [ %indvars.iv.next.i, %"13.i" ], [ 1, %"11.i" ]
    start value:i64 1
    ind   value:  %indvars.iv.i = phi i64 [ %indvars.iv.next.i, %"13.i" ], [ 1, %"11.i" ]
    next  value:  %indvars.iv.next.i = add nuw nsw i64 %indvars.iv.i, 1
    end   value:  %141 = icmp eq i32 %140, 3
    cycles:i32 2

除了一些基本信息,循环分析还给出了 **cycles** --- 循环的次数,可能为常数或者是一
个表达式, **start value** --- 开始值, **next value** --- 步进值, **end value**
--- 结束值, **ind value** --- 归纳变量自身

当需要对结果进行验证的时候,可以从简单验证和完整验证两方面入手,简单验证即直接从
输出信息中验证,完整验证则是对照这ir重新分析一遍.

使用简单验证的方法如下: *归纳变量* 的第二个参数应该等于开始变量,归纳变量的第一
个变量应该等于步进, *步进* 应该等于归纳变量加上一个数, *结果* 则是icmp 指令的第
二个参数, 最后的循环数等于结果减去开始. 

6. ValueProfiling
==================

llvm-loop 能够分析出循环的次数,对于那些不能够分析出来的会在最后说明 couldn't
unresolved,另外还可以使用 [#]_ ::

   opt -load src/libLLVMPred.so -loop-cycle-simplify -insert-value-profiling input.bc -o output.bc

命令将找出来的循环cycle进行ValueProfiling插桩,(通过 llvm-prof__ ),生成的bitcode
经过llc和链接成可执行文件,运行之后可以得到llvmprof.out的结果.

.. [#] -  -loop-cycle-simplify 是Pass,比-loop-cycle多了一些详细的print方法,只有它内部使用了value插桩
       -  -insert-value-profiling 是Pass,在main函数中插入计数器的代码.

对于MPI程序,需要编译llvm-prof的时候开启 ``OUTPUT_HASPID`` 选项,在生成文件名后面
追加进程号,从而避免写入冲突.

通过使用 ``llvm-prof -list-all`` 可以得到一个简单的报告,使用 ``llvm-prof
-value-content`` 可以针对ValueProfiling输出详细的内容,

插桩细节
---------

bt.A.value
-----------

如下是bt.A.opt3的输出(摘取前20行):

.. include:: bt.A.value/list.log
   :literal:
   :end-line: 30

__ https://github.com/xiehuc/llvm-prof

从左到右依次是 [index] [trapedNum] [trapedTarget] [Position] . [index]十分重要,
需要根据它来建立映射. [trapedNum] 是捕获的次数. [Position] 是Call语句所在的函数
和BasicBlock

如下是使用-value-content来查看具体的值内容,用压缩格式表示,所以还是比较直观的:

.. include:: bt.A.value/value.log
   :end-line: 20
   :literal:

它的顺序是没有排序的,也就是所第几行就表示 [index] 是几.这样和上面的结果对应起来
就可以找出代码中的位置,括号中的数字是捕获次数,可以看到其实很多情况下捕获的值都
是一样的,也就是说循环次数是固定不变的,表明这个循环次数是 *可优化* 的.

然后llvm-pred提供了一个 ``drawline.py`` 的脚本帮助将value-content的输出绘制成
图形,更加方便观察.根据机器上安装的python3或者是python2,使用 ``<python>
drawline.py value.log outdir`` 来在outdir目录下面生成图像.下面分别是 #1,#2,#100

|bt.img.1| |bt.img.2| |bt.img.100|

.. |bt.img.1| image:: bt.A.value/1.png
   :scale: 22
.. |bt.img.2| image:: bt.A.value/2.png
   :scale: 22
.. |bt.img.100| image:: bt.A.value/100.png
   :scale: 22

#1是什么都没有(没有捕获),#2是单点,#100是所有的值都相等(可能是常数或者是变量).

cgpop_db.value
----------------

cgpop_db.value 使用 ``mpirun -np 24 ./cgpop_db.value`` 运行,每个进程都导出一个
文件,从#2094到#2117 下面简单列出其中#2094的内容,其它内容可自行打开目录查看.

简报模式:

.. include:: cgpop_db.value/2094.list.log
   :end-line: 30
   :literal:

内容模式:

.. include:: cgpop_db.value/2094.log
   :number-lines: 100
   :start-line: 100
   :end-line: 130
   :literal:

cgpop_db.value 的数据更加有意义一些,不像bt.A.value都是不变量,cgpop有几个特殊的
value呈现了不同的模式 [#]_

.. [#] 分别是#2094线程的#60,#93,#97,#123,#132,#138

|cgpop.2094.60| |cgpop.2094.93| |cgpop.2094.97|

|cgpop.2094.123| |cgpop.2094.132| |cgpop.2094.138|

.. |cgpop.2094.60| image:: cgpop_db.value/2094/60.png
   :scale: 22
.. |cgpop.2094.93| image:: cgpop_db.value/2094/93.png
   :scale: 22
.. |cgpop.2094.97| image:: cgpop_db.value/2094/97.png
   :scale: 22
.. |cgpop.2094.123| image:: cgpop_db.value/2094/123.png
   :scale: 22
.. |cgpop.2094.132| image:: cgpop_db.value/2094/132.png
   :scale: 22
.. |cgpop.2094.138| image:: cgpop_db.value/2094/138.png
   :scale: 22

其中可以看出其变化模式有线性增长#123,间断变化#132. 

edge和value profiling对比测试
-------------------------------

由于ValueProfiling也会收集一些基本块的执行频率,所以可以和EdgeProfiling的做对比,
简单验证一下正确性.

注意EdgeProfiling的正确使用 [#]_

.. [#] 参见 llvm-cookbook *Q: 如何正确的使用 LLVM 的 edge profiling?*

下面是简单的bt.A的对比数据.

.. list-table:: EdgeProfiling(down) compare ValueProfiling(upon)
   :widths: 100

   +  -  .. include:: bt.A.value/list.log 
            :literal:
            :start-line: 8
            :end-line: 28
   +  -  .. include:: bt.A.edge/bt.A.edge.log
            :literal:
            :start-line: 33
            :end-line: 54

比较对应的基本块的执行频率,可以得到两者是相等的,另外ValueProfiling的 
:math:`\sum E_{loop}\times C\ge E_{header}`, 其中 :math:`E_{loop}\text{和}C` 是
ValueProfiling中的捕获次数和循环次数, :math:`E_{header}` 是Loop的Header所在的
BasicBlock在EdgeProfiling中的执行频数. 因为捕获的插桩位置是Loop的Preheader,也就
是说是在循环外面,然后循环次数就是一次完整的循环所运行的次数. 这样捕获了多少次乘
以一次循环的次数,就是循环总共运行的次数和.现在,一个循环最典型结构就是Header,所
以就拿Header为研究对象了.大于的情况是在循环有多个出口,我们计算只是计算真退出,在
循环提前退出的情况下就明显达不到上界.

总结
-----

通过ValueProfiling得到了数据的变化模式特征之后,更能帮助我们进行一些推导假设.例
如对于不变的数,我们可以大胆的假设在其它数据规模下运行也是不变的,可能数的值会变
化,但是值的确定能够在程序运行的初期就确定,表明这个值是我们努力下就能够从源代码
的数据依赖分析中获取到的.也即它的数据依赖不太复杂.

对于线性增长的数,我们也可以大胆的假设它下次运行的时候也是线性增长的.

对于突变的数,我们需要首先手工分析一下它,了解为什么会突变,以及一些常见的突变原因
.然后再想想这里可以做些什么.

7. pretty-print
=================

pretty-print 是不借助其它信息(如Profiling)直接从源代码静态分析出Value的表达式的
过程. 使用 [#]_ ::

   opt -load src/libLLVMPred.so -analyze -loop-cycle-simplify bt.A.opt3.bc

来开启.当然,能力受限,不能够得出精细的结论.实现细节见cookbook. 这里主要讨论日志信息:

.. [#] -loop-cycle是原始的cycle,-loop-cycle-simplify则是pretty-print的结果,但是
   区别只是打印方式不同而已,在bitcode优化方面没有区别.

**bt.A.opt3** 分析结果__

__ bt.A.opt3/pretty-print.log

.. include:: bt.A.opt3/pretty-print.log
   :literal: 
   :end-line: 10

可以看到,基本上都找出来了,比较复杂的还有
``cycles:{*%ksize}||{{*%ksize}||{{*%ksize}||{{(i32)(*(i64*)(@global_[0][1][2]))-1}||{*%ksize}}}}-1 - 1`` 
,反正都和@global_这个全局变量有关. 但是这个全局变量是不是经常重新给它赋值
pretty-print还做不了,另外可以看到,没有自身引用 |Delta| ,所以整个计算复杂程度没
有cgpop的高.(其实从源代码中分析,是只初始化了一次的,所以bt.A的大部分循环次数都是
常数)

**cgpop_db.opt3** 分析结果__

__ cgpop_db.opt3/pretty-print.log

.. include:: cgpop_db.opt3/pretty-print.log
   :end-line: 10
   :literal:

cgpop的输出则复杂得多,其中有一些如同::

   *(%struct.appmd_t*)(*%blocks[0][0])[(i64)(1||{Δ#1 + 1}) *
   {(*%blocks[0][3][0][0] != 0)?*%blocks[0][3][0][0]:1} -
   {(*%blocks[0][3][0][0] != 0)?*%blocks[ 0][3][0][0]:1}][8][3][0][2] -
   *(%struct.appmd_t*)(*%blocks[0][0])[(i64)(1||{Δ#1 + 1}) *
   {(*%blocks[0][3][0][0] != 0)?*%blocks[0][3][0][0]:1} - {(*%blocks[0][3
   ][0][0] != 0)?*%blocks[0][3][0][0]:1}][8][3][0][1]

这个循环的主体是访问%blocks[0][0],其中第一个参数是一个自增长序列,还乘以了一个可
变系数.

**手动分析验证方法**

手动分析验证的目的在于检查错误和调整bug,其方法也是同分析的过程类似,从需要分析的
目标Value开始反向画树状的SSA,一步一步的检查为什么会得出错误的输出. 需要注意括号
匹配是否正确.

8. MDAResolve
===============

simplify过程是在分析出了cycle之后,尝试将没有解开的Value(那些追溯到Load指令的地
方)通过内存依赖分析给解决出来. 然后继续分析.simplify和pretty-pring过程比较相近,
区别在于后者只是简单的文字转换打印,而前者试图绕过分析截至的Load指令,找出对应的
store的地址,并且继续分析下去.

.. note::

   在之前的代码,simplify使用MemoryDependenciesAnalysis来实现. 在新代码中, 使用
   了Resolver来提供更好的solve

由于该分析的特殊性,不能保证100%的成功率,也许做完了才回过头来发现,其实是根本无法
实现的.

例如:分析 ``__io_serial_MOD_read_appmd`` 的结果为::

   ::resolved list
        %loop-cycle = sub i64 %573, %572, !dbg !1124
        %573 = load i64* %404, align 8, !dbg !1124
        store i64 %373, i64* %404, align 8, !dbg !1107
        %373 = sext i32 %371 to i64, !dbg !1107
        %572 = load i64* %403, align 8, !dbg !1124
        store i64 1, i64* %403, align 8, !dbg !1107
      i64 1
   ::unresolved
        %371 = load i32* %nx_block, align 4, !dbg !1107

pretty-print给出的结果为: ``Cycles:*%iglob[0][3][0][2] - *%iglob[0][3][0][1]``
而simplify整理之后的结果为: ``*%nx_block -1`` 
后者比前者精简不少.结果的含义更加明确. 但是 ``%nx_block`` 则无法再solve下去了.
原因是 ``%nx_block`` 的赋值为::

   %12 = call i32 @__netcdf_MOD_nf90_inquire_dimension\
      (i32* %fh, i32* %dim_nx, [0 x i8]* null, i32* %nx_block, i32 0) \
      #2, !dbg !1125

是通过调用函数来赋值的,这种情况还没有分析到.因此无法solve.

分析日志
---------

本分析日志记录那些没有能够solve的Value的原因.方便以后逐条从简到难的攻破

function: __io_serial_MOD_read_appmd
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

**Loop** : %"217"<header><latch><exiting>
   **unresolved** : %371 = load i32* %nx_block, align 4, !dbg !1107

   赋值是在call语句中完成的::

      %12 = call i32 @__netcdf_MOD_nf90_inquire_dimension\
         (i32* %fh, i32* %dim_nx, [0 x i8]* null, i32* %nx_block, i32 0) \
         #2, !dbg !1125

**Loop** : %"220"<header><latch><exiting>
    **unresolved** : %611 = load i64* %437, align 8, !dbg !1125 ; 
    %610 = load i64* %436, align 8, !dbg !1125

function: __io_serial_MOD_write_appmd
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~

**Loop** : %"202"<header><latch><exiting>
   **unresolved** : %484 = load i64* %483, align 8, !dbg !1145


9. Slash and Shrink
======================

SlashShrink总是和小核(minicore)挂钩的, 为了正确的使用SlashShrink, 可以使用如下的命令::

   SHRINK_LEVEL=1 opt -load src/libLLVMPred.so -loop-cycle-simplify -Shrink 

例如分析bt.A.opt3的原始bitcode的大小是176.9KB, 经过切削之后只有65.9KB, 原始程序
执行时间是: real  2m0.041s user	1m58.683s sys	0m0.720s, 小核的执行时间只有:
real	0m4.282s user	0m4.250s sys	0m0.013s. 可见达到了我们的要求.

在削减cgpop的时候需要标记一些特别的系统函数, 所以使用::

   LIBCALL_FILE=../LibCall.txt opt -load src/libLLVMPred.so -loop-cycle-simplify -Shrink

Shrink中借用了LibCallFunctionInfo来标记那些重要的函数, 而我们实现的
LibCallFunctionInfo可以从 ``LIBCALL_FILE`` 的环境变量中读取文件, 并构造数组. 这
无疑比写死在代码里面更加灵活. 注意本来也可以使用 ``cl::opt<>`` 来实现传入参数.
不过不知道为什么呢, 我不太喜欢 ``cl::opt`` 感觉会把 ``opt -help`` 搞得好乱.

现在实现先暂用Mod来表示函数重要, 但是它的原义是会写入内存, 并不等价于这个函数重要

然后, ``_gfortran_stop_string`` 这个函数十分重要, 因为它的作用和 ``exit(0)`` 是
一样的, 虽然名字上完全看不出来.

MPI的所有函数都是很重要的

10. Print Helper
=================

LLVMPred 提供了一些非常好用的小工具来帮助调试, 查看程序的信息, 掌握这些工具能帮
助你更加容易应对这个困难的项目.

Env
----

一个打印LLVMPred所使用的环境变量的工具, LLVMPred偏好环境变量, 因为它使用方式多
种多样, 即可以针对一条语句的范围, 又可以用export针对整个会话的范围, 还可以写到
bashrc永久生效. 总之, 能帮助你使用opt时不用输入冗长的指令. 因此 *Env* 是帮助你
快速查看当前设置了哪些环境变量::

   opt -load src/libLLVMPred.so -Env /dev/null -disable-output

   SHRINK_LEVEL:   2
   LIBCALL_FILE:   ../LibCall.txt
   IGNOREFUNC_FILE:   ../IgnoreFunc~.txt

Cg
---

虽然llvm有自己的 ``-print-callgraph`` 不过那个信息太冗余了, 我们在进行切削的时
候, 有时候需要从根节点进行切削, 这个时候使用Cg就十分方便了, 它只会打印模块内的
Callgraph, 并且是以树形式显示出来的. 十分的直观::

   opt -load src/libLLVMPred.so -Cg cgpop.O3.bc -disable-output

从Cg上就能够大致的看出程序的结构, 分为 init, solve, check, 因此我们首当其冲的是
进行切削 check, 然后是solve, init则保持不动.

Call
-----

同Cg, 这里Call是LibCall的含义, 因为我们进行切削的时候会保留标准函数不动. 这些标
准函数都是十分重要的. 然后为了确切的了解到底哪些函数里面调用了标准函数, 是不是
能够正确的切削. 所以就可以使用Call, 来查看. 例如MPI的一系列的函数, 如bcast, 等
等实际上是十分重要的. 包含这些调用的函数自然也是十分重要的::

   opt -load src/libLLVMPred.so -Call cgpop.O3.bc -disable-output

   main:
      mpi_init_
      llvm.memcpy.p0i8.p0i8.i64
      mpi_finalize_

11. DDGraph
=============

为了方便的查看数据依赖图, 并且观察其中的错误, 特别使用LLVM的GraphWriter接口制作
了DDGraph. 通过它, 能够将找到的循环次数的依赖以图形化的方式表现出来!!非常好用!!::

   opt -load libLLVMPred.so -Ddg -loop-cycle-simplify

Ddg只是loop-cycle-simplify循环的一个参数, 使用它能够生成依赖图. 使用dot工具能够
转化成人工可读的格式::

   dot -Tsvg -o test.svg /tmp/***.dot

例如: `ddg.svg`__

__ graph/ddg.svg

需要特别注意的是: 所有未解开依赖的节点使用 *虚点边框(dotted)* 表示,所有隐式依赖
使用 *红色线条* 表示. 隐式依赖就是那些使用UseOnlyResolve或者是MDAResolve找到的
依赖, 从load指令出发,找出依赖的store指令.

12. DDGraph::expr()
====================

expr()的使用是和pretty_print的完全一样. 关键在于需要在config.h.in中使用宏定义
``CYCLE_EXPR_USE_DDG`` 指定是使用expr()还是pretty_print. 然后在原来pretty_print
生成的表达式的位置, 就会使用expr()来代替pretty_print.

13. SLGlobalProfiling
=======================

SLGlobalProfiling 见llvm-prof的wiki. 它的使用方法是::

   $ opt -load libLLVMProfiling.so -insert-slg-profiling input.bc -o output.bc

然后编译运行, 生成出来的out文件使用 ``llvm-prof input.bc llvmprof.out`` 查看, (
由于它取得的结果不是一个次数, 所以不支持unsort, list-all等等方法) 例如::

    39.   %13 = load i32* @__linear_MOD_nactive, align 4, !tbaa !0
     -->  store i32 %170, i32* @__linear_MOD_nactive, align 4, !tbaa !0		 ## __linear_MOD_initdof:"42"	
    40.   %28 = load i32* %27, align 4, !tbaa !0
     -->  store i32 %11, i32* %36, align 4, !tbaa !0		 ## __linear_MOD_formhalodofck:"6"	
    41.   %40 = load i32* @__linear_MOD_nactive, align 4, !tbaa !0
     -->  store i32 %170, i32* @__linear_MOD_nactive, align 4, !tbaa !0		 ## __linear_MOD_initdof:"42"	
    42.   %49 = load i32* %48, align 4, !tbaa !0
     -->  store i32 %116, i32* %128, align 4, !tbaa !0		 ## __linear_MOD_initdof:"33"	
    43.   %17 = load i32* @__simple_domain_MOD_nblocks_tropic, align 4, !tbaa !0

表明 编号为39的load指令依赖的store指令为 i32 %170. 同时位于
``__linear_MOD_initdof`` 函数的 ``"42"`` 号基本块内.

14. 带Profiling的Resolver
==========================

Resolver<SLGResolve> 能够读取SLGProfiling的信息, 并用于分析依赖. 

新代码中LoopSimplify依赖了ProfileInfo. 是一个AnalysisGroup. 如果什么都不做, 它
就是用NoProfileInfo实现. 什么数据都不提供. 但是如果我们在opt中指定. 它就会初始
化好ProfileInfo.

然后又因为我们使用的是 Resolver<UseOnlyResolve,SLGResolve>. 在UseOnlyResolve分
析失败之后, 就会去尝试SLGResolve. 于是我们之前指定的ProfileInfo就生效了.

命令行指定ProfileInfo使用的是::

   opt -load src/libLLVMPred.so -profile-info-file=llvmprof.out -profile-loader -Ddg -loop-cycle-simplify input.bc

.. note::

   但是,实际上在修了一个UseOnlyResolve的bug之后. 大部分情况UseOnlyResolve在全局
   变量上都能解析出来, 因此也就不会去用SLGResolve. 导致SLGResolve的发挥的效果比
   我们预想得要小得多得多.

15. GVInfo的使用
=================

GVInfo是一个AnalysisPass. 所以使用::

   opt -load src/libLLVMPred.so -analyze -GVinfo input.bc 

结果类似于:

. include:: GVinfo.log

