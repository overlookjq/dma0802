#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
回归测试主脚本 - Python 2.7.5 兼容版本
功能：
1. 读取配置文件
2. 执行编译
3. 仿真所有用例（支持多次回归，种子随机）
4. 检查 log 中的 uvm_err
5. 打印失败用例的详细信息（用例名、种子、log路径）
"""

import os
import sys
import subprocess
import re
import time
import random
from datetime import datetime


class RegressionTest:
    def __init__(self, config_file="regression_config.py"):
        """
        初始化回归测试

        Args:
            config_file: 配置文件路径
        """
        self.config_file = config_file
        self.load_config()

        # 创建日志目录
        if not os.path.exists(self.log_dir):
            os.makedirs(self.log_dir)

        # 结果存储
        self.results = {}
        self.test_instances = []  # [(test_name, seed, iteration, sim_args, display_name), ...]
        self.failed_instances = []  # 存储失败的测试实例

    def load_config(self):
        """加载配置文件"""
        if not os.path.exists(self.config_file):
            print "\n❌ 配置文件不存在: %s" % self.config_file
            sys.exit(1)

        # 动态导入配置
        config_dir = os.path.dirname(os.path.abspath(self.config_file))
        config_name = os.path.splitext(os.path.basename(self.config_file))[0]

        if config_dir not in sys.path:
            sys.path.insert(0, config_dir)

        try:
            config_module = __import__(config_name)
            self.compile_cmd = getattr(config_module, 'COMPILE_CMD', 'make build')
            self.test_cases = getattr(config_module, 'TEST_CASES', [])
            self.sim_cmd_template = getattr(config_module, 'SIM_CMD_TEMPLATE', 'make sim TC={test} SEED={seed}')
            self.log_dir = getattr(config_module, 'LOG_DIR', 'regression_logs')
            self.random_seed_range = getattr(config_module, 'RANDOM_SEED_RANGE', (1, 999999))
            self.compile_timeout = getattr(config_module, 'COMPILE_TIMEOUT', 3600)
            self.sim_timeout = getattr(config_module, 'SIM_TIMEOUT', 1800)

            print "\n✅ 配置文件加载成功: %s" % self.config_file
            print "   编译命令: %s" % self.compile_cmd
            print "   仿真命令模板: %s" % self.sim_cmd_template
            print "   日志目录: %s" % self.log_dir

        except Exception as e:
            print "\n❌ 加载配置文件失败: %s" % str(e)
            sys.exit(1)

    def generate_test_instances(self):
        """根据配置生成所有测试实例（种子全部随机）"""
        self.test_instances = []

        print "\n" + "="*60
        print "生成测试实例"
        print "="*60

        for test_case in self.test_cases:
            fixed_seed = None
            if len(test_case) == 2:
                test_name, iterations = test_case
                sim_args = ""
                display_name = test_name
            elif len(test_case) == 3:
                test_name, iterations, sim_args = test_case
                display_name = test_name
            elif len(test_case) == 4:
                test_name, iterations, sim_args, display_name = test_case
                fixed_seed = None
            elif len(test_case) == 5:
                test_name, iterations, sim_args, display_name, fixed_seed = test_case
            else:
                raise ValueError("Invalid TEST_CASES entry: %s" % str(test_case))

            print "\n测试用例: %s" % display_name
            print "回归次数: %d" % iterations
            if sim_args:
                print "附加仿真参数: %s" % sim_args

            # 生成随机种子
            seeds = ([fixed_seed] * iterations if fixed_seed is not None
                     else self.generate_random_seeds(iterations))
            print "随机种子: %s" % str(seeds)

            # 创建测试实例
            for i, seed in enumerate(seeds, 1):
                self.test_instances.append((test_name, seed, i, sim_args, display_name))

        print "\n" + "="*60
        print "总计 %d 个测试实例" % len(self.test_instances)
        print "="*60

    def generate_random_seeds(self, count):
        """生成随机种子列表"""
        seeds = []
        # 使用时间戳和进程ID初始化随机数，确保每次运行种子不同
        random.seed(int(time.time() * 1000) + os.getpid())

        for _ in range(count):
            seed = random.randint(self.random_seed_range[0], self.random_seed_range[1])
            seeds.append(seed)

        return seeds

    def run_command(self, cmd, log_file=None, timeout=3600):
        """
        执行系统命令（终极解决方案：直接重定向，避免所有管道问题）
        """
        print "\n" + "="*60
        print "Executing: %s" % cmd
        print "="*60 + "\n"

        if log_file:
            # 直接重定向到文件，完全避免管道问题
            cmd = "%s > %s 2>&1" % (cmd, log_file)

        try:
            # 使用超时执行
            import signal

            def timeout_handler(signum, frame):
                raise TimeoutError("Command timeout")

            signal.signal(signal.SIGALRM, timeout_handler)
            signal.alarm(timeout)

            start_time = time.time()
            return_code = subprocess.call(cmd, shell=True)
            elapsed = time.time() - start_time

            signal.alarm(0)  # 取消定时器

            # 读取日志文件内容
            if log_file and os.path.exists(log_file):
                with open(log_file, 'r') as f:
                    output = f.read()
            else:
                output = ""

            print "\n✅ Command completed in %.2f seconds" % elapsed
            return return_code, output, ""

        except TimeoutError:
            print "\n⚠️  Command timeout after %d seconds" % timeout
            return -1, "", "Timeout expired"
        except Exception as e:
            print "\n❌ Error executing command: %s" % str(e)
            return -1, "", str(e)

    def compile(self):
        """
        执行编译

        Returns:
            bool: 编译是否成功
        """
        print "\n" + "="*60
        print "STARTING COMPILATION"
        print "="*60

        compile_log = os.path.join(self.log_dir, "compile.log")
        if os.path.exists(compile_log):
            os.remove(compile_log)  # 清除旧日志

        return_code, _, _ = self.run_command(self.compile_cmd, compile_log, self.compile_timeout)

        if return_code == 0:
            print "\n✅ Compilation successful!"
            return True
        else:
            print "\n❌ Compilation failed!"
            return False

    def check_uvm_errors(self, log_file):
        """
        检查日志文件中的 UVM 错误

        Args:
            log_file: 日志文件路径

        Returns:
            dict: 包含错误信息的字典
        """
        if not os.path.exists(log_file):
            return {
                'has_errors': True,
                'error_count': 0,
                'errors': ['Log file not found'],
                'uvm_fatal_count': 0,
                'uvm_error_count': 0,
                'uvm_warning_count': 0
            }

        with open(log_file, 'r') as f:
            content = f.read()

        # 查找各种 UVM 错误
        uvm_fatal_pattern = r'UVM_FATAL.*@'
        uvm_error_pattern = r'UVM_ERROR.*@'
        uvm_warning_pattern = r'UVM_WARNING.*@'

        uvm_fatals = re.findall(uvm_fatal_pattern, content, re.IGNORECASE)
        uvm_errors = re.findall(uvm_error_pattern, content, re.IGNORECASE)
        uvm_warnings = re.findall(uvm_warning_pattern, content, re.IGNORECASE)

        # 查找具体的错误信息
        error_details = []
        lines = content.split('\n')
        for i, line in enumerate(lines):
            if 'UVM_ERROR' in line.upper() or 'UVM_FATAL' in line.upper():
                # 获取错误上下文
                context_start = max(0, i - 2)
                context_end = min(len(lines), i + 3)
                context = '\n'.join(lines[context_start:context_end])
                error_details.append("Line %d:\n%s\n" % (i+1, context))

        has_errors = len(uvm_fatals) > 0 or len(uvm_errors) > 0

        return {
            'has_errors': has_errors,
            'error_count': len(uvm_fatals) + len(uvm_errors),
            'errors': error_details,
            'uvm_fatal_count': len(uvm_fatals),
            'uvm_error_count': len(uvm_errors),
            'uvm_warning_count': len(uvm_warnings)
        }

    def run_test_instance(self, test_name, seed, iteration, sim_args="", display_name=None):
        """
        运行单个测试实例

        Args:
            test_name: 测试用例名称
            seed: 随机种子
            iteration: 迭代次数

        Returns:
            dict: 测试结果
        """
        print "\n" + "="*60
        if display_name is None:
            display_name = test_name
        print "Running test: %s (Iteration %d, Seed %d)" % (display_name, iteration, seed)
        print "="*60

        start_time = time.time()

        # 生成仿真命令
        sim_cmd = self.sim_cmd_template.replace('{test}', test_name).replace('{seed}', str(seed))
        sim_cmd = sim_cmd.replace('{sim_args}', sim_args).replace('{label}', display_name)

        # 生成日志文件名
        timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        log_filename = "%s_iter%d_seed%d_%s.log" % (display_name, iteration, seed, timestamp)
        log_file = os.path.join(self.log_dir, log_filename)

        # 执行仿真
        return_code, _, _ = self.run_command(sim_cmd, log_file, self.sim_timeout)

        # 检查 UVM 错误
        error_info = self.check_uvm_errors(log_file)

        elapsed_time = time.time() - start_time

        result = {
            'test_name': display_name,
            'seed': seed,
            'iteration': iteration,
            'return_code': return_code,
            'log_file': log_file,
            'elapsed_time': elapsed_time,
            'has_errors': error_info['has_errors'],
            'error_count': error_info['error_count'],
            'uvm_fatal_count': error_info['uvm_fatal_count'],
            'uvm_error_count': error_info['uvm_error_count'],
            'uvm_warning_count': error_info['uvm_warning_count'],
            'errors': error_info['errors']
        }

        # 判断测试是否通过
        passed = (return_code == 0) and (not error_info['has_errors'])
        result['passed'] = passed

        return result

    def run_all_tests(self):
        """
        运行所有测试实例
        """
        print "\n" + "="*60
        print "STARTING REGRESSION TEST"
        print "="*60

        self.generate_test_instances()

        total_tests = len(self.test_instances)
        passed_tests = 0
        failed_tests = 0

        for i, (test_name, seed, iteration, sim_args, display_name) in enumerate(self.test_instances, 1):
            print "\n[%d/%d] " % (i, total_tests),
            sys.stdout.flush()

            result = self.run_test_instance(test_name, seed, iteration, sim_args, display_name)

            # 存储结果
            key = "%s_iter%d_seed%d" % (display_name, iteration, seed)
            self.results[key] = result

            if result['passed']:
                print "\n✅ Test '%s' Iteration %d (Seed %d) PASSED" % (display_name, iteration, seed)
                passed_tests += 1
            else:
                print "\n❌ Test '%s' Iteration %d (Seed %d) FAILED" % (display_name, iteration, seed)
                failed_tests += 1

                # 记录失败的实例
                self.failed_instances.append(result)

                # 打印错误详情
                if result['has_errors']:
                    print "   UVM Errors: %d" % result['error_count']
                    print "   UVM Fatals: %d" % result['uvm_fatal_count']
                    print "   UVM Warnings: %d" % result['uvm_warning_count']
                    if result['errors']:
                        print "\n   Error details:"
                        for error in result['errors'][:3]:  # 只显示前3个错误
                            print "   %s" % error

        # 打印总结报告
        self.print_summary(passed_tests, failed_tests, total_tests)

        # 保存详细报告
        self.save_detailed_report()

    def print_summary(self, passed, failed, total):
        """
        打印测试总结报告
        """
        print "\n" + "="*60
        print "REGRESSION TEST SUMMARY"
        print "="*60

        print "\nTotal Test Instances: %d" % total
        print "Passed: %d (%.1f%%)" % (passed, float(passed)/total*100 if total > 0 else 0)
        print "Failed: %d (%.1f%%)" % (failed, float(failed)/total*100 if total > 0 else 0)

        # 按测试用例统计
        print "\n" + "-"*60
        print "Statistics by Test Case:"
        print "-"*60

        test_stats = {}
        for key, result in self.results.items():
            test_name = result['test_name']
            if test_name not in test_stats:
                test_stats[test_name] = {'total': 0, 'passed': 0, 'failed': 0}

            test_stats[test_name]['total'] += 1
            if result['passed']:
                test_stats[test_name]['passed'] += 1
            else:
                test_stats[test_name]['failed'] += 1

        for test_name, stats in sorted(test_stats.items()):
            total_t = stats['total']
            passed_t = stats['passed']
            failed_t = stats['failed']
            print "\n%s:" % test_name
            print "  Total: %d, Passed: %d, Failed: %d (%.1f%% pass rate)" % (
                total_t, passed_t, failed_t, float(passed_t)/total_t*100 if total_t > 0 else 0
            )

        # 显示失败的测试（详细信息：用例名、种子、log路径）
        if failed > 0:
            print "\n" + "="*60
            print "FAILED TEST INSTANCES DETAILS"
            print "="*60
            print "\n以下测试实例失败，请检查对应的日志文件：\n"

            for i, result in enumerate(self.failed_instances, 1):
                print "%d. 用例名称: %s" % (i, result['test_name'])
                print "   种子(Seed): %d" % result['seed']
                print "   迭代次数: %d" % result['iteration']
                print "   Log路径: %s" % result['log_file']
                print "   返回码: %d" % result['return_code']
                print "   仿真时间: %.2f秒" % result['elapsed_time']
                print "   UVM错误统计: Fatal=%d, Error=%d, Warning=%d" % (
                    result['uvm_fatal_count'],
                    result['uvm_error_count'],
                    result['uvm_warning_count']
                )
                print ""

        print "="*60

        if failed == 0:
            print "\n✅ ALL TESTS PASSED!"
        else:
            print "\n❌ %d TEST INSTANCE(S) FAILED" % failed
            print "\n⚠️  请查看上述失败用例的详细信息，检查对应的日志文件进行调试。"
        print "="*60 + "\n"

    def save_detailed_report(self):
        """保存详细报告到文件"""
        report_file = os.path.join(self.log_dir, "regression_report.txt")

        with open(report_file, 'w') as f:
            f.write("="*60 + "\n")
            f.write("REGRESSION TEST DETAILED REPORT\n")
            f.write("="*60 + "\n")
            f.write("Generated: %s\n" % datetime.now().strftime("%Y-%m-%d %H:%M:%S"))
            f.write("\n")

            # 总体统计
            total = len(self.results)
            passed = sum(1 for r in self.results.values() if r['passed'])
            failed = total - passed

            f.write("Overall Statistics:\n")
            f.write("-" * 60 + "\n")
            f.write("Total Test Instances: %d\n" % total)
            f.write("Passed: %d (%.1f%%)\n" % (passed, float(passed)/total*100 if total > 0 else 0))
            f.write("Failed: %d (%.1f%%)\n" % (failed, float(failed)/total*100 if total > 0 else 0))
            f.write("\n")

            # 按测试用例统计
            f.write("Statistics by Test Case:\n")
            f.write("-" * 60 + "\n")

            test_stats = {}
            for key, result in self.results.items():
                test_name = result['test_name']
                if test_name not in test_stats:
                    test_stats[test_name] = {'total': 0, 'passed': 0, 'failed': 0, 'seeds': []}

                test_stats[test_name]['total'] += 1
                if result['passed']:
                    test_stats[test_name]['passed'] += 1
                else:
                    test_stats[test_name]['failed'] += 1
                test_stats[test_name]['seeds'].append(result['seed'])

            for test_name, stats in sorted(test_stats.items()):
                total_t = stats['total']
                passed_t = stats['passed']
                failed_t = stats['failed']
                f.write("\n%s:\n" % test_name)
                f.write("  Total: %d, Passed: %d, Failed: %d (%.1f%% pass rate)\n" % (
                    total_t, passed_t, failed_t, float(passed_t)/total_t*100 if total_t > 0 else 0
                ))
                f.write("  Seeds: %s\n" % ', '.join(map(str, stats['seeds'])))

            # 失败详情
            if failed > 0:
                f.write("\n" + "="*60 + "\n")
                f.write("FAILED TEST INSTANCES DETAILS\n")
                f.write("="*60 + "\n")

                for i, result in enumerate(self.failed_instances, 1):
                    f.write("\n%d. 用例名称: %s\n" % (i, result['test_name']))
                    f.write("   种子(Seed): %d\n" % result['seed'])
                    f.write("   迭代次数: %d\n" % result['iteration'])
                    f.write("   Log路径: %s\n" % result['log_file'])
                    f.write("   返回码: %d\n" % result['return_code'])
                    f.write("   仿真时间: %.2f秒\n" % result['elapsed_time'])
                    f.write("   UVM错误统计: Fatal=%d, Error=%d, Warning=%d\n" % (
                        result['uvm_fatal_count'],
                        result['uvm_error_count'],
                        result['uvm_warning_count']
                    ))

                    if result['errors']:
                        f.write("   错误详情:\n")
                        for error in result['errors'][:5]:  # 只显示前5个错误
                            f.write("     %s\n" % error.strip())

            f.write("\n" + "="*60 + "\n")

        print "✅ Detailed report saved to: %s" % report_file


def main():
    # 创建回归测试对象
    regression = RegressionTest(config_file="regress_cfg.py")

    # 1. 执行编译
    if not regression.compile():
        print "\n❌ Compilation failed. Exiting..."
        sys.exit(1)

    # 2. 运行所有测试
    regression.run_all_tests()

    # 3. 检查是否有失败的测试
    failed_tests = [name for name, result in regression.results.items() if not result['passed']]

    if failed_tests:
        sys.exit(1)
    else:
        sys.exit(0)


if __name__ == '__main__':
    main()
